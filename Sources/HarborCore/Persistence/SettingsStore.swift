import Foundation

/// Loads and saves `HarborSettings`.
public protocol SettingsStoring: AnyObject {
    func load() throws -> HarborSettings
    func save(_ settings: HarborSettings) throws
}

public enum SettingsStoreError: Error, Equatable {
    case unsupportedSchema(Int)
    case corrupt(String)
}

/// JSON file store with atomic writes, a rolling backup and forward migration.
///
/// File: `~/Library/Application Support/Harbor/settings.json`
/// Backup: `settings.backup.json` (last good file, used if the main one is corrupt).
public final class JSONFileSettingsStore: SettingsStoring {
    public let fileURL: URL
    private let fileManager: FileManager
    private let logger: HarborLogger

    public init(fileURL: URL, fileManager: FileManager = .default, logger: HarborLogger = PrintLogger()) {
        self.fileURL = fileURL; self.fileManager = fileManager; self.logger = logger
    }

    public static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Harbor", isDirectory: true)
    }

    public var backupURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("settings.backup.json") }

    public static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    public static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }

    public func load() throws -> HarborSettings {
        guard fileManager.fileExists(atPath: fileURL.path) else { return HarborSettings.makeDefault() }
        do {
            return try decode(Data(contentsOf: fileURL))
        } catch let error as SettingsStoreError {
            throw error
        } catch {
            logger.error("settings.json unreadable (\(error)); trying backup", category: "settings")
            if let data = try? Data(contentsOf: backupURL), let s = try? decode(data) { return s }
            throw SettingsStoreError.corrupt(String(describing: error))
        }
    }

    public func save(_ settings: HarborSettings) throws {
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.makeEncoder().encode(settings)
        if fileManager.fileExists(atPath: fileURL.path) {
            try? fileManager.removeItem(at: backupURL)
            try? fileManager.copyItem(at: fileURL, to: backupURL)
        }
        try data.write(to: fileURL, options: .atomic)
    }

    private func decode(_ data: Data) throws -> HarborSettings {
        let migrated = try SettingsMigrator.migrate(data)
        return try Self.makeDecoder().decode(HarborSettings.self, from: migrated)
    }
}

/// Upgrades older settings JSON to the current schema, one version at a time.
public enum SettingsMigrator {
    public static func migrate(_ data: Data) throws -> Data {
        guard var obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SettingsStoreError.corrupt("root is not an object")
        }
        var version = obj["schemaVersion"] as? Int ?? 0
        if version > HarborSettings.currentSchemaVersion { throw SettingsStoreError.unsupportedSchema(version) }
        while version < HarborSettings.currentSchemaVersion {
            obj = try step(from: version, obj)
            version += 1
            obj["schemaVersion"] = version
        }
        return try JSONSerialization.data(withJSONObject: obj)
    }

    static func step(from version: Int, _ obj: [String: Any]) throws -> [String: Any] {
        switch version {
        case 0:
            // v0 (pre-release) had no schemaVersion; nothing else changed.
            return obj
        default:
            return obj
        }
    }
}

/// In-memory store for tests and previews.
public final class InMemorySettingsStore: SettingsStoring {
    public var stored: HarborSettings?
    public private(set) var saveCount = 0
    public init(_ initial: HarborSettings? = nil) { stored = initial }
    public func load() throws -> HarborSettings { stored ?? HarborSettings.makeDefault() }
    public func save(_ settings: HarborSettings) throws { stored = settings; saveCount += 1 }
}
