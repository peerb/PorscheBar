import Foundation
import LocalAuthentication

/// Callback interface for UI updates triggered by the refresh lifecycle.
protocol RefreshControllerDelegate: AnyObject {
    func refreshControllerDidUpdate(_ controller: RefreshController)
    func refreshController(_ controller: RefreshController, didUpdateBattery percent: Int, range: String?)
    func refreshControllerNeedsCredentials(_ controller: RefreshController)
    func refreshControllerPromptCaptcha(_ controller: RefreshController, svg: String) async -> String?
}

/// Owns the refresh lifecycle: timer, biometric auth, data fetching, and state.
/// Delegates all UI work back to `RefreshControllerDelegate`.
class RefreshController {
    weak var delegate: RefreshControllerDelegate?

    private(set) var lastError: String = ""
    private(set) var isRefreshing: Bool = false
    private var refreshTimer: Timer?

    var refreshInterval: TimeInterval {
        let stored = UserDefaults.standard.double(forKey: Keys.refreshInterval)
        return stored > 0 ? stored : Keys.defaultRefreshInterval
    }

    // MARK: - Startup

    func startUp() {
        if UserDefaults.standard.bool(forKey: Keys.credentialsConfigured) {
            rescheduleTimer()
            authenticateAndRefresh()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.delegate?.refreshControllerNeedsCredentials(self)
            }
        }
    }

    // MARK: - Authentication

    func authenticateAndRefresh() {
        let context = LAContext()
        var biometryError: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &biometryError) {
            context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Access your Porsche vehicle data"
            ) { [weak self] success, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if success {
                        self.refresh()
                    } else if let error, (error as NSError).code != LAError.userCancel.rawValue {
                        self.lastError = "Touch ID required to refresh"
                        self.delegate?.refreshControllerDidUpdate(self)
                    }
                }
            }
        } else {
            refresh()
        }
    }

    // MARK: - Refresh

    func refresh() {
        isRefreshing = true
        delegate?.refreshControllerDidUpdate(self)

        Task { [weak self] in
            do {
                let data = try await PorscheAPIClient.shared.fetchSOC { [weak self] svg, _ in
                    guard let self else { return nil }
                    return await self.delegate?.refreshControllerPromptCaptcha(self, svg: svg)
                }
                guard let self else { return }
                await MainActor.run { [self] in
                    self.delegate?.refreshController(self, didUpdateBattery: data.batteryLevel ?? 0,
                                                     range: data.rangeKm.map { "\($0) km" })
                    self.lastError = ""
                    self.isRefreshing = false
                    self.delegate?.refreshControllerDidUpdate(self)
                }
            } catch {
                guard let self else { return }
                await MainActor.run { [self] in
                    self.isRefreshing = false
                    let msg = error.localizedDescription
                    NSLog("PorscheBar: error: %@", msg)
                    if case .notAuthenticated = error as? PorscheBarError {
                        self.delegate?.refreshControllerNeedsCredentials(self)
                    } else {
                        self.lastError = msg
                        self.delegate?.refreshControllerDidUpdate(self)
                    }
                }
            }
        }
    }

    // MARK: - Timer

    func rescheduleTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func setRefreshInterval(_ seconds: TimeInterval) {
        UserDefaults.standard.set(seconds, forKey: Keys.refreshInterval)
        rescheduleTimer()
    }

    // MARK: - Vehicle Selection

    func selectVehicle(vin: String) {
        UserDefaults.standard.set(vin, forKey: Keys.selectedVin)
        refresh()
    }

    // MARK: - Credentials

    func saveCredentials(email: String, password: String) {
        KeychainHelper.deleteAllItems()
        KeychainHelper.save(email, forKey: Keys.email)
        KeychainHelper.save(password, forKey: Keys.password)
        UserDefaults.standard.set(true, forKey: Keys.credentialsConfigured)
        PorscheAPIClient.shared.reloadCredentials()
        rescheduleTimer()
        authenticateAndRefresh()
    }

    // MARK: - Sign Out

    func signOut() {
        PorscheAPIClient.shared.clearAll()
        KeychainHelper.deleteAllItems()
        UserDefaults.standard.removeObject(forKey: Keys.selectedVin)
        UserDefaults.standard.removeObject(forKey: Keys.credentialsConfigured)
        lastError = ""
        isRefreshing = false
    }
}
