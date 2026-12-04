import Foundation

/// A tiny persistent key-value store backed by one JSON file. Each extension
/// gets its own instance (in its support directory), so extensions can't read
/// each other's data. Writes are atomic and coalesced.
public final class FileKeyValueStore: KeyValueStoring, @unchecked Sendable {
    public let fileURL: URL
    private var values: [String: JSONValue]
    private let lock = NSLock()
    /// Limit per store to stop a runaway extension filling the disk.
    public var maxBytes = 1 * 1024 * 1024

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL), let dict = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
            values = dict
        } else {
            values = [:]
        }
    }

    public func value(forKey key: String) -> JSONValue? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }

    public func set(_ value: JSONValue?, forKey key: String) {
        lock.lock()
        let previous = values[key]
        values[key] = value
        let snapshot = values
        lock.unlock()
        do {
            let data = try JSONEncoder().encode(snapshot)
            guard data.count <= maxBytes else {
                lock.lock(); values[key] = previous; lock.unlock()
                return
            }
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Storage is best effort; the in-memory value stays for this run.
        }
    }

    public var allKeys: [String] { lock.lock(); defer { lock.unlock() }; return Array(values.keys) }
}
