import Foundation
import Security
import HarborCore

/// Keeps extension settings of type `secret` (API tokens, passwords) in the user's
/// login Keychain as generic passwords, so they never land in settings.json, in
/// exported settings backups or in logs.
///
/// Service `app.harbor.extension-secrets`, account `<extension id>/<setting key>`.
/// Uses the file-based login keychain (works for unsigned/ad-hoc builds); macOS may
/// ask once to allow access after Harbor is rebuilt with a different signature.
public final class KeychainSecretStore: SecretStoring, @unchecked Sendable {
    public static let service = "app.harbor.extension-secrets"

    public enum KeychainError: LocalizedError {
        case status(OSStatus)
        public var errorDescription: String? {
            switch self {
            case .status(let s):
                let text = SecCopyErrorMessageString(s, nil).map { $0 as String } ?? "OSStatus \(s)"
                return "Keychain: \(text)"
            }
        }
    }

    public init() {}

    private func query(_ extensionID: String, _ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.service,
         kSecAttrAccount as String: extensionID + "/" + key]
    }

    public func secret(extensionID: String, key: String) -> String? {
        var q = query(extensionID, key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setSecret(_ value: String?, extensionID: String, key: String) throws {
        let q = query(extensionID, key)
        guard let value else {
            let status = SecItemDelete(q as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError.status(status) }
            return
        }
        let data = Data(value.utf8)
        let update = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw KeychainError.status(update) }
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrLabel as String] = "Harbor extension setting (\(extensionID))"
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.status(status) }
    }
}
