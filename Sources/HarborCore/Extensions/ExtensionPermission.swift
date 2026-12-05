import Foundation

/// A capability an extension must declare in its manifest and the user must
/// grant before Harbor gives the extension access to it.
public enum ExtensionPermission: Hashable, Codable, Sendable, CustomStringConvertible {
    case network(hosts: [String])
    case calendar
    case reminders
    case location
    case mediaControl
    case systemStats
    case notifications
    case clipboard
    /// Run the extension's own script / executable.
    case runScript
    /// Read files under the given paths (supports `~`).
    case fileRead(paths: [String])
    /// Send Apple Events to an app.
    case automation(bundleID: String)
    /// Listen on a local Unix socket under Harbor's support directory.
    case localSocket(name: String)
    case accessibility
    case screenRecording
    /// Record from the microphone and turn speech into text on this Mac.
    case microphone

    /// Stable string key, stored in `ExtensionUserState.grantedPermissions`.
    public var key: String {
        switch self {
        case .network(let hosts): return "network:" + hosts.sorted().joined(separator: ",")
        case .calendar: return "calendar"
        case .reminders: return "reminders"
        case .location: return "location"
        case .mediaControl: return "mediaControl"
        case .systemStats: return "systemStats"
        case .notifications: return "notifications"
        case .clipboard: return "clipboard"
        case .runScript: return "runScript"
        case .fileRead(let paths): return "fileRead:" + paths.sorted().joined(separator: ",")
        case .automation(let b): return "automation:" + b
        case .localSocket(let n): return "localSocket:" + n
        case .accessibility: return "accessibility"
        case .screenRecording: return "screenRecording"
        case .microphone: return "microphone"
        }
    }

    public var description: String { key }

    /// How risky the permission is, used to order and colour the permission sheet.
    public enum Risk: Int, Comparable, Sendable { case low, medium, high
        public static func < (l: Risk, r: Risk) -> Bool { l.rawValue < r.rawValue }
    }

    public var risk: Risk {
        switch self {
        case .systemStats, .notifications, .mediaControl: return .low
        case .network, .calendar, .reminders, .location, .clipboard, .localSocket, .automation: return .medium
        case .runScript, .fileRead, .accessibility, .screenRecording, .microphone: return .high
        }
    }

    public var title: String {
        switch self {
        case .network(let hosts): return hosts.isEmpty ? "Network access" : "Connect to " + hosts.joined(separator: ", ")
        case .calendar: return "Read your calendars"
        case .reminders: return "Read your reminders"
        case .location: return "Use your approximate location"
        case .mediaControl: return "See and control what's playing"
        case .systemStats: return "Read CPU, memory, disk and network usage"
        case .notifications: return "Show notifications"
        case .clipboard: return "Read and write the clipboard"
        case .runScript: return "Run its own script on your Mac"
        case .fileRead(let paths): return "Read files in " + paths.joined(separator: ", ")
        case .automation(let b): return "Control \(b) with Apple Events"
        case .localSocket(let n): return "Receive local events on socket \"\(n)\""
        case .accessibility: return "Use Accessibility to see and move windows"
        case .screenRecording: return "Capture window images"
        case .microphone: return "Use the microphone and speech recognition"
        }
    }

    public var symbolName: String {
        switch self {
        case .network: return "network"
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .location: return "location"
        case .mediaControl: return "play.circle"
        case .systemStats: return "gauge.with.dots.needle.33percent"
        case .notifications: return "bell.badge"
        case .clipboard: return "doc.on.clipboard"
        case .runScript: return "terminal"
        case .fileRead: return "folder"
        case .automation: return "applescript"
        case .localSocket: return "point.3.connected.trianglepath.dotted"
        case .accessibility: return "accessibility"
        case .screenRecording: return "rectangle.dashed.badge.record"
        case .microphone: return "mic"
        }
    }

    // Manifest encoding: either a bare string ("calendar") or an object
    // ({"network": ["api.open-meteo.com"]}).
    private enum ObjKey: String, CodingKey { case network, fileRead, automation, localSocket }

    public init(from decoder: Decoder) throws {
        if let c = try? decoder.singleValueContainer(), let s = try? c.decode(String.self) {
            guard let p = ExtensionPermission(simpleKey: s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown permission '\(s)'")
            }
            self = p; return
        }
        let c = try decoder.container(keyedBy: ObjKey.self)
        if let hosts = try c.decodeIfPresent([String].self, forKey: .network) { self = .network(hosts: hosts) }
        else if let paths = try c.decodeIfPresent([String].self, forKey: .fileRead) { self = .fileRead(paths: paths) }
        else if let b = try c.decodeIfPresent(String.self, forKey: .automation) { self = .automation(bundleID: b) }
        else if let n = try c.decodeIfPresent(String.self, forKey: .localSocket) { self = .localSocket(name: n) }
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown permission object")) }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .network(let hosts): var c = encoder.container(keyedBy: ObjKey.self); try c.encode(hosts, forKey: .network)
        case .fileRead(let paths): var c = encoder.container(keyedBy: ObjKey.self); try c.encode(paths, forKey: .fileRead)
        case .automation(let b): var c = encoder.container(keyedBy: ObjKey.self); try c.encode(b, forKey: .automation)
        case .localSocket(let n): var c = encoder.container(keyedBy: ObjKey.self); try c.encode(n, forKey: .localSocket)
        default: var c = encoder.singleValueContainer(); try c.encode(key)
        }
    }

    init?(simpleKey: String) {
        switch simpleKey {
        case "network": self = .network(hosts: [])
        case "calendar": self = .calendar
        case "reminders": self = .reminders
        case "location": self = .location
        case "mediaControl": self = .mediaControl
        case "systemStats": self = .systemStats
        case "notifications": self = .notifications
        case "clipboard": self = .clipboard
        case "runScript": self = .runScript
        case "accessibility": self = .accessibility
        case "screenRecording": self = .screenRecording
        case "microphone": self = .microphone
        default: return nil
        }
    }
}
