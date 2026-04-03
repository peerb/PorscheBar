import AppKit
import Foundation
import os
import Vision

// MARK: - Logger

/// App-wide logger using Apple's unified logging system.
/// View in Console.app — filter by subsystem "com.peerb.PorscheBar".
let log = Logger(subsystem: "com.peerb.PorscheBar", category: "app")

// MARK: - API Client

/// Singleton that bridges between the SwiftPorscheConnect library and the app's UI layer.
///
/// Manages vehicle data, image downloads, and captcha handling.
/// The UI reads cached properties (`vehicles`, `vehicleImages`, `lastSOC`, etc.)
/// and triggers updates via ``fetchSOC(captchaProvider:)``.
class PorscheAPIClient {
    static let shared = PorscheAPIClient()

    private var api: PorscheConnectAPI?

    /// VIN of the currently selected vehicle.
    private(set) var vin: String?
    /// All vehicles in the account.
    private(set) var vehicles: [PCVehicleListItem] = []
    /// Small side-view images keyed by VIN (used for menu bar icon).
    private(set) var vehicleIcons: [String: NSImage] = [:]
    /// Full-size images keyed by VIN then angle (e.g. `["WP0...": ["frontView": img]]`).
    private(set) var vehicleImages: [String: [String: NSImage]] = [:]
    /// Odometer readings keyed by VIN.
    private(set) var mileageKm: [String: Int] = [:]
    /// Lock status keyed by VIN.
    private(set) var isLocked: [String: Bool] = [:]
    /// Last known battery percentage.
    private(set) var lastSOC: Int?
    /// Last known range string (e.g., "183 km").
    private(set) var lastRange: String?

    private init() {
        vin = KeychainHelper.load(forKey: Keys.vin)
        initAPI()
        log.info("init: vin=\(self.vin ?? "nil", privacy: .private)")
    }

    /// Create the API client from Keychain credentials.
    private func initAPI() {
        guard let email = KeychainHelper.load(forKey: Keys.email),
              let password = KeychainHelper.load(forKey: Keys.password),
              !email.isEmpty else { return }
        api = PorscheConnectAPI(email: email, password: password, tokenStore: KeychainTokenStore())
    }

    // MARK: - Public API

    typealias CaptchaProvider = (_ svg: String, _ state: String) async -> String?

    /// Fetch vehicle data from the Porsche API.
    ///
    /// - Parameter captchaProvider: Called on captcha challenge. Return the user's code, or `nil` to cancel.
    /// - Returns: The fetched vehicle data.
    func fetchSOC(captchaProvider: @escaping CaptchaProvider) async throws -> PorscheConnectAPI.VehicleData {
        guard let api else { throw PorscheBarError.notAuthenticated }

        let selectedVin = UserDefaults.standard.string(forKey: Keys.selectedVin)
        log.info("=== fetchSOC (Swift native) ===")

        do {
            let data = try await api.fetchVehicleData(selectedVin: selectedVin)
            applyData(data)
            log.info("SOC=\(data.batteryLevel.map(String.init) ?? "nil"), range=\(data.rangeKm.map { "\($0) km" } ?? "nil")")
            return data
        } catch let error as PorscheConnectError {
            guard case .captchaRequired(let captcha) = error else { throw error }
            return try await handleCaptcha(captcha, api: api, selectedVin: selectedVin,
                                           captchaProvider: captchaProvider)
        }
    }

    // MARK: - Captcha Handling

    /// Handle a captcha challenge: try Vision OCR auto-solve, fall back to manual UI.
    private func handleCaptcha(
        _ captcha: PorscheCaptcha,
        api: PorscheConnectAPI,
        selectedVin: String?,
        captchaProvider: @escaping CaptchaProvider
    ) async throws -> PorscheConnectAPI.VehicleData {
        log.info("Captcha required")

        let code: String
        if let autoCode = await tryAutoSolveCaptcha(svg: captcha.image) {
            log.info("Auto-solved captcha: \(autoCode)")
            code = autoCode
        } else if let manualCode = await captchaProvider(captcha.image, captcha.state),
                  !manualCode.isEmpty {
            code = manualCode
        } else {
            throw PorscheBarError.captchaCancelled
        }

        _ = try await api.auth.loginWithCaptcha(code: code, state: captcha.state)
        let data = try await api.fetchVehicleData(selectedVin: selectedVin)
        applyData(data)
        return data
    }

    // MARK: - Captcha Auto-Solve (Vision OCR)

    private enum OCR {
        static let upscaleFactor: CGFloat = 4
        static let minConfidence: Float = 0.4
        static let minCharacters = 3
    }

    /// Attempt to solve a captcha image using Vision OCR.
    /// Returns `nil` if decoding, upscaling, or recognition fails.
    private func tryAutoSolveCaptcha(svg: String) async -> String? {
        guard let source = imageFromDataURI(svg) else {
            log.warning("Auto-solve: could not decode captcha image")
            return nil
        }
        guard let cgImage = upscale(source, by: OCR.upscaleFactor) else {
            log.warning("Auto-solve: could not get CGImage")
            return nil
        }
        let result = await recognizeText(in: cgImage)
        log.info("Auto-solve OCR result: \(result ?? "nil")")
        return result
    }

    /// Scale an image up for better OCR accuracy and return a CGImage.
    private func upscale(_ source: NSImage, by factor: CGFloat) -> CGImage? {
        let destSize = NSSize(width: source.size.width * factor, height: source.size.height * factor)
        let dest = NSImage(size: destSize)
        dest.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(origin: .zero, size: destSize))
        dest.unlockFocus()
        return dest.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// Run Vision text recognition on a CGImage. Returns alphanumeric characters if enough are found.
    private func recognizeText(in cgImage: CGImage) async -> String? {
        await withCheckedContinuation { continuation in
            let req = VNRecognizeTextRequest { obs, _ in
                let words = (obs.results as? [VNRecognizedTextObservation] ?? [])
                    .compactMap { $0.topCandidates(1).first }
                    .filter  { $0.confidence > OCR.minConfidence }
                    .map     { $0.string }
                    .joined()
                let alphanum = words.filter { $0.isLetter || $0.isNumber }
                continuation.resume(returning: alphanum.count >= OCR.minCharacters ? alphanum : nil)
            }
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            if (try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([req])) == nil {
                continuation.resume(returning: nil)
            }
        }
    }

    // MARK: - Apply Fetched Data

    /// Store fetched vehicle data and trigger image downloads.
    private func applyData(_ data: PorscheConnectAPI.VehicleData) {
        let selectedVin = data.selectedVehicle.vin

        if !selectedVin.isEmpty {
            vin = selectedVin
            KeychainHelper.save(selectedVin, forKey: Keys.vin)
        }

        vehicles = data.vehicles

        // Small icon for menu bar
        if let sideUrl = data.pictures["sideView"],
           let url = resizedImageURL(sideUrl, width: 120, height: 68) {
            downloadIcon(for: selectedVin, from: url)
        }

        // Full-size images for all available angles
        for (angle, urlStr) in data.pictures {
            if let url = resizedImageURL(urlStr, width: 480, height: 270) {
                downloadAngleImage(for: selectedVin, angle: angle, from: url)
            }
        }

        if let km = data.mileageKm { mileageKm[selectedVin] = km }
        if let locked = data.isLocked { isLocked[selectedVin] = locked }
        lastSOC = data.batteryLevel
        lastRange = data.rangeKm.map { "\($0) km" }
    }

    /// Replace the default 640x360 dimensions in a Porsche image URL.
    private func resizedImageURL(_ urlString: String, width: Int, height: Int) -> URL? {
        let resized = urlString.replacingOccurrences(of: "width=640", with: "width=\(width)")
                               .replacingOccurrences(of: "height=360", with: "height=\(height)")
        return URL(string: resized)
    }

    // MARK: - Image Downloading

    /// Download the small menu bar icon for a VIN. Skips if already cached.
    private func downloadIcon(for vin: String, from url: URL) {
        guard vehicleIcons[vin] == nil else { return }
        downloadAndCache(url: url) { [weak self] img in
            self?.vehicleIcons[vin] = img
        }
    }

    /// Download a full-size angle image for a VIN. Skips if already cached.
    private func downloadAngleImage(for vin: String, angle: String, from url: URL) {
        if vehicleImages[vin]?[angle] != nil { return }
        downloadAndCache(url: url) { [weak self] img in
            self?.vehicleImages[vin, default: [:]][angle] = img
        }
    }

    private func downloadAndCache(url: URL, apply: @escaping (NSImage) -> Void) {
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let img = NSImage(data: data) else { return }
            img.isTemplate = false
            DispatchQueue.main.async {
                apply(img)
                NotificationCenter.default.post(name: .vehicleImagesUpdated, object: nil)
            }
        }.resume()
    }

    // MARK: - Sign Out

    /// Clear all cached data, delete tokens, and reset the API client.
    func clearAll() {
        vin = nil
        vehicles = []
        vehicleIcons = [:]
        vehicleImages = [:]
        mileageKm = [:]
        isLocked = [:]
        lastSOC = nil
        lastRange = nil
        api = nil
        KeychainHelper.delete(forKey: Keys.vin)
        KeychainTokenStore().delete()
        // Clean up legacy plaintext token file if it exists
        let legacyPath = (NSHomeDirectory() as NSString).appendingPathComponent(".porschebar/tokens.json")
        try? FileManager.default.removeItem(atPath: legacyPath)
        log.info("clearAll: signed out")
    }

    /// Re-initialize the API client after credentials change.
    func reloadCredentials() {
        initAPI()
    }
}

/// Notification posted when vehicle images finish downloading.
extension Notification.Name {
    static let vehicleImagesUpdated = Notification.Name("PorscheBarVehicleImagesUpdated")
}
