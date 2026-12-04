import Foundation

/// A snapshot of a running application, produced by the platform layer from
/// `NSWorkspace.runningApplications`.
public struct RunningAppInfo: Hashable, Identifiable, Sendable {
    public var processID: Int32
    public var bundleIdentifier: String?
    public var name: String
    public var path: String?
    public var isActive: Bool
    public var isHidden: Bool
    public var launchDate: Date?
    /// Finished launching? (false while bouncing)
    public var isFinishedLaunching: Bool

    public init(processID: Int32, bundleIdentifier: String?, name: String, path: String? = nil, isActive: Bool = false,
                isHidden: Bool = false, launchDate: Date? = nil, isFinishedLaunching: Bool = true) {
        self.processID = processID; self.bundleIdentifier = bundleIdentifier; self.name = name; self.path = path
        self.isActive = isActive; self.isHidden = isHidden; self.launchDate = launchDate; self.isFinishedLaunching = isFinishedLaunching
    }

    public var id: Int32 { processID }

    public func matches(_ ref: AppReference) -> Bool {
        if let b = ref.bundleIdentifier, let mine = bundleIdentifier { return b.caseInsensitiveCompare(mine) == .orderedSame }
        if let p = ref.path, let mine = path { return (p as NSString).standardizingPath == (mine as NSString).standardizingPath }
        return false
    }

    public var reference: AppReference { AppReference(bundleIdentifier: bundleIdentifier, path: path, displayName: name) }
}

/// Dynamic per-app state that decorates an icon.
public struct AppDecoration: Hashable, Sendable {
    public var isRunning: Bool
    public var isActive: Bool
    public var badge: String?
    public var needsAttention: Bool
    public var isLaunching: Bool
    /// 0...1 progress from a download or an extension ("live progress").
    public var progress: Double?
    /// Live status pill set by an extension ("Exporting · 42 %", a call timer, a build result).
    public var status: AppStatus?

    public init(isRunning: Bool = false, isActive: Bool = false, badge: String? = nil, needsAttention: Bool = false, isLaunching: Bool = false,
                progress: Double? = nil, status: AppStatus? = nil) {
        self.isRunning = isRunning; self.isActive = isActive; self.badge = badge
        self.needsAttention = needsAttention; self.isLaunching = isLaunching; self.progress = progress
        self.status = status
    }

    public static let none = AppDecoration()
}
