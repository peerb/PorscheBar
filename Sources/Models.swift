import AppKit
import Foundation

// MARK: - Data URI

/// Decode a base64 data URI (e.g. "data:image/png;base64,...") into an NSImage.
func imageFromDataURI(_ dataURI: String) -> NSImage? {
    guard let commaIdx = dataURI.firstIndex(of: ","),
          let data = Data(base64Encoded: String(dataURI[dataURI.index(after: commaIdx)...])),
          let image = NSImage(data: data) else { return nil }
    return image
}

// MARK: - String Constants

/// Centralized keys for Keychain and UserDefaults access.
enum Keys {
    // Keychain
    static let email    = "email"
    static let password = "password"
    static let vin      = "vin"

    // UserDefaults
    static let selectedVin          = "selectedVin"
    static let credentialsConfigured = "credentialsConfigured"
    static let refreshInterval       = "refreshInterval"

    // Defaults
    static let defaultRefreshInterval: TimeInterval = 300  // 5 minutes
}

// MARK: - Errors

/// App-level errors (distinct from `PorscheConnectError` which covers API/auth).
enum PorscheBarError: LocalizedError {
    /// No credentials stored in Keychain.
    case notAuthenticated
    /// User dismissed the captcha dialog.
    case captchaCancelled

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return "Not authenticated"
        case .captchaCancelled: return "Captcha cancelled"
        }
    }
}
