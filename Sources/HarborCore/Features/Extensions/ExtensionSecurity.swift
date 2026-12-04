import Foundation

// Pure security checks and limits for the extension host (see Docs/notes/extensions.md,
// "Security review"). Foundation-only so every rule is unit tested on Linux.

// MARK: - Paths

extension ExtensionPaths {
    /// A folder name that can't name the parent, the folder itself or a hidden folder,
    /// whatever the extension id is (defence in depth: ids are validated too).
    public static func safeFolderName(for id: String) -> String {
        let name = folderName(for: id)
        if name.isEmpty || name.hasPrefix(".") { return "_" + name }
        return name
    }

    /// Relative paths of symbolic links in `folder` whose target resolves outside it.
    /// Such links let an extension read (web) or overwrite/trash (install, uninstall)
    /// files it was never given, so they block loading.
    public static func escapingSymlinks(in folder: URL, maxDepth: Int = 6, limit: Int = 5000,
                                        fileManager: FileManager = .default) -> [String] {
        let base = folder.standardizedFileURL.resolvingSymlinksInPath()
        var out: [String] = []
        var visited = 0
        func walk(_ dir: URL, _ prefix: String, _ depth: Int) {
            guard depth <= maxDepth, visited < limit,
                  let items = try? fileManager.contentsOfDirectory(atPath: dir.path) else { return }
            for name in items.sorted() {
                visited += 1
                if visited > limit { return }
                let url = dir.appendingPathComponent(name)
                let rel = prefix.isEmpty ? name : prefix + "/" + name
                let attrs = try? fileManager.attributesOfItem(atPath: url.path)   // does not follow links
                let type = attrs?[.type] as? FileAttributeType
                if type == .typeSymbolicLink {
                    if !isInside(url, folder: base) { out.append(rel) }
                    // Links that stay inside are walked through their target, which is inside anyway.
                } else if type == .typeDirectory {
                    walk(url, rel, depth + 1)
                }
            }
        }
        walk(base, "", 0)
        return out
    }

    /// True if `child` is a direct child of `parent`, compared without resolving
    /// symbolic links (the link itself is what gets deleted, never its target).
    public static func isDirectChild(_ child: URL, of parent: URL) -> Bool {
        let c = child.standardizedFileURL.path
        let p = parent.standardizedFileURL.path
        let prefix = p.hasSuffix("/") ? p : p + "/"
        guard c.hasPrefix(prefix) else { return false }
        let rest = c.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return !rest.isEmpty && !rest.contains("/") && rest != "." && rest != ".."
    }
}

// MARK: - Network hosts

/// Host patterns for the `network` permission: `api.example.com`, `*.example.com`,
/// `localhost`, `127.0.0.1`. No schemes, ports, paths or wildcards elsewhere.
public enum HostPattern {
    private static let label = "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?"
    private static let regex = try! NSRegularExpression(pattern: "^(\\*\\.)?\(label)(\\.\(label))*$")

    public static func isValid(_ pattern: String) -> Bool {
        let p = pattern.lowercased()
        guard p.count <= 253, p != "*" else { return false }
        return regex.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)) != nil
    }
}

/// Builds the WebKit content rule list (JSON) that blocks every network load from a
/// web extension except to its granted hosts.
///
/// WebKit's `url-filter` is a restricted regex: no `|` alternation, no `{n}`, so each
/// scheme gets its own rule (a filter with `|` fails to compile, and a list that fails
/// to compile used to mean *no* blocking at all).
public enum WebContentRules {
    public static let schemes = ["https?", "wss?"]

    /// nil if a host pattern is invalid (callers then refuse to load the page).
    public static func json(allowedHosts: [String]) -> String? {
        var rules: [[String: Any]] = []
        for s in schemes {
            rules.append(["trigger": ["url-filter": "^\(s)://"], "action": ["type": "block"]])
        }
        for host in allowedHosts {
            guard HostPattern.isValid(host) else { return nil }
            let h = host.lowercased()
            let wildcard = h.hasPrefix("*.")
            let bare = (wildcard ? String(h.dropFirst(2)) : h).replacingOccurrences(of: ".", with: "\\.")
            for s in schemes {
                // The host must be followed by an optional port and `/`, so neither
                // `example.com.evil.net` nor `example.com:x@evil.net` (userinfo) match.
                let tail = "(:[0-9]+)?/"
                let filter = wildcard ? "^\(s)://([^/:@]*\\.)?\(bare)\(tail)" : "^\(s)://\(bare)\(tail)"
                rules.append(["trigger": ["url-filter": filter, "url-filter-is-case-sensitive": false],
                              "action": ["type": "ignore-previous-rules"]])
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys]) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Rate limiting

/// A token bucket: `capacity` events at once, refilled at `perSecond`.
/// Used for the web bridge, `openURL` and the Claude socket.
public struct TokenBucket: Sendable {
    public let capacity: Double
    public let perSecond: Double
    private var tokens: Double
    private var last: Date?

    public init(capacity: Double, perSecond: Double) {
        self.capacity = capacity; self.perSecond = perSecond; self.tokens = capacity
    }

    /// Takes one token if available.
    public mutating func take(at now: Date = Date()) -> Bool {
        if let last { tokens = min(capacity, tokens + max(0, now.timeIntervalSince(last)) * perSecond) }
        last = now
        guard tokens >= 1 else { return false }
        tokens -= 1
        return true
    }
}

// MARK: - Web bridge limits

public enum WebBridgeLimits {
    /// A whole message, as JSON.
    public static let maxMessageBytes = 64 * 1024
    /// Log and console lines.
    public static let maxLogLength = 4_000
    public static let maxBadgeLength = 16
    public static let maxBundleIDLength = 255
    public static let maxURLLength = 2_048
    public static let maxPhaseMessageLength = 300
    public static let maxStoreKeyLength = 128
    /// Messages per second (burst 200).
    public static let messagesPerSecond: Double = 100
    /// `harbor.openURL` per minute (burst 3), so a page can't flood the browser.
    public static let openURLsPerMinute: Double = 6

    static func clip(_ s: String?, _ n: Int) -> String? { s.map { $0.count <= n ? $0 : String($0.prefix(n)) } }

    /// The approximate JSON size of a bridge message body.
    public static func encodedSize(_ value: JSONValue) -> Int {
        (try? JSONEncoder().encode(value).count) ?? Int.max
    }
}

// MARK: - Secrets

/// Settings of type `secret` are kept in the Keychain, not in settings.json.
public enum ExtensionSecrets {
    public static func secretKeys(_ manifest: ExtensionManifest) -> Set<String> {
        Set(manifest.settings.filter { $0.type == .secret }.map(\.key))
    }

    /// What to change after the user edited settings.
    public struct Split: Equatable, Sendable {
        /// Settings safe to persist in plain JSON.
        public var plain: [String: JSONValue]
        /// Secrets to store (non-empty strings).
        public var store: [String: String]
        /// Secrets the user cleared.
        public var delete: Set<String>
    }

    /// Splits edited settings. A secret key that is absent is left untouched
    /// (so editing another field never erases a stored secret).
    public static func split(_ settings: [String: JSONValue], secretKeys: Set<String>) -> Split {
        var out = Split(plain: [:], store: [:], delete: [])
        for (k, v) in settings {
            guard secretKeys.contains(k) else { out.plain[k] = v; continue }
            if let s = v.stringValue, !s.isEmpty { out.store[k] = s } else { out.delete.insert(k) }
        }
        return out
    }

    /// Settings with stored secrets put back, for the running extension and the form.
    public static func merged(_ plain: [String: JSONValue], secrets: [String: String]) -> [String: JSONValue] {
        var out = plain
        for (k, v) in secrets { out[k] = .string(v) }
        return out
    }

    /// Text safe for logs: secret values replaced.
    public static func redacted(_ settings: [String: JSONValue], secretKeys: Set<String>) -> [String: JSONValue] {
        var out = settings
        for k in secretKeys where out[k] != nil { out[k] = .string("••••") }
        return out
    }
}

/// Where secret settings live (the Keychain on macOS; a dictionary in tests).
public protocol SecretStoring: AnyObject {
    func secret(extensionID: String, key: String) -> String?
    func setSecret(_ value: String?, extensionID: String, key: String) throws
}

/// In-memory secret store (tests, `swift run` without a keychain).
public final class InMemorySecretStore: SecretStoring, @unchecked Sendable {
    private var values: [String: String] = [:]
    private let lock = NSLock()
    public init() {}
    public func secret(extensionID: String, key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[extensionID + "/" + key]
    }
    public func setSecret(_ value: String?, extensionID: String, key: String) throws {
        lock.lock(); defer { lock.unlock() }
        values[extensionID + "/" + key] = value
    }
}

// MARK: - Local socket

public enum LocalSocketLimits {
    /// Bytes per connection (one hook payload).
    public static let maxConnectionBytes = 256 * 1024
    /// Connections handled at once; more are closed immediately.
    public static let maxConcurrentConnections = 8
    /// A connection must deliver its payload within this time.
    public static let connectionDeadline: TimeInterval = 3
    /// Events per second (burst 100).
    public static let eventsPerSecond: Double = 50
}
