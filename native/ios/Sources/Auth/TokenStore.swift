import Foundation
import Security

/// Where the native API bearer token lives between launches.
protocol TokenStore: AnyObject, Sendable {
    func read() -> String?
    func write(_ token: String)
    func clear()
}

/// The token as one generic-password Keychain item, readable only on this device
/// once it has been unlocked after boot.
final class KeychainTokenStore: TokenStore, @unchecked Sendable {
    private let service: String
    private let account = "native_api_token"

    init(service: String = "fr.armandmgt.selvan.native-api") {
        self.service = service
    }

    func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8).flatMap { $0.isEmpty ? nil : $0 }
    }

    func write(_ token: String) {
        clear()
        var query = baseQuery
        query[kSecValueData as String] = Data(token.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    /// Keychain items outlive the app's deletion, so a reinstall would come back
    /// signed in to whatever account last used the device. User defaults go with
    /// the app, so a missing marker means this is the first launch of an install.
    func clearIfFreshInstall(defaults: UserDefaults = .standard) {
        let marker = "installed"
        guard !defaults.bool(forKey: marker) else { return }
        clear()
        defaults.set(true, forKey: marker)
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
