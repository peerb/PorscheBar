import Foundation

/// Stores OAuth2 tokens in Keychain instead of a plaintext file.
/// Implements `PorscheTokenStore` from the SwiftPorscheConnect package.
class KeychainTokenStore: PorscheTokenStore {
    private let key = "oauth_token"

    func load() -> PorscheToken? {
        guard let json = KeychainHelper.load(forKey: key),
              let data = json.data(using: .utf8),
              let token = try? JSONDecoder().decode(PorscheToken.self, from: data) else { return nil }
        return token
    }

    func save(_ token: PorscheToken) {
        guard let data = try? JSONEncoder().encode(token),
              let json = String(data: data, encoding: .utf8) else { return }
        KeychainHelper.save(json, forKey: key)
    }

    func delete() {
        KeychainHelper.delete(forKey: key)
    }
}
