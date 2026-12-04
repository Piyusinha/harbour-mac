import Foundation
import HarborCore

/// `KeyValueStoring` on top of `UserDefaults`, namespaced by a key prefix
/// (one prefix per extension). Values are stored as JSON data.
public final class UserDefaultsKeyValueStore: KeyValueStoring {
    private let defaults: UserDefaults
    private let prefix: String

    public init(suite: String, prefix: String) {
        self.defaults = UserDefaults(suiteName: suite) ?? .standard
        self.prefix = prefix.hasSuffix(".") ? prefix : prefix + "."
    }

    public func value(forKey key: String) -> JSONValue? {
        guard let data = defaults.data(forKey: prefix + key) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }

    public func set(_ value: JSONValue?, forKey key: String) {
        guard let value, let data = try? JSONEncoder().encode(value) else {
            defaults.removeObject(forKey: prefix + key); return
        }
        defaults.set(data, forKey: prefix + key)
    }

    /// Removes every key under this store's prefix (used on uninstall).
    public func removeAll() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
