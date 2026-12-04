import AppKit
import HarborCore

/// Mirrors `NSWorkspace.runningApplications` (regular, Dock-visible apps only)
/// and republishes on launch/terminate/activate/hide notifications.
public final class WorkspaceRunningAppsService: RunningAppsProviding {
    private let broadcaster = Broadcaster<[RunningAppInfo]>(initial: [])
    private var observers: [NSObjectProtocol] = []
    private let workspace: NSWorkspace

    public init(workspace: NSWorkspace = .shared) {
        self.workspace = workspace
        let center = workspace.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.willLaunchApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        refresh()
    }

    deinit { observers.forEach { workspace.notificationCenter.removeObserver($0) } }

    public var runningApps: [RunningAppInfo] { broadcaster.latest ?? [] }

    public func subscribe(_ handler: @escaping ([RunningAppInfo]) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }

    /// Rebuilds the snapshot. Cheap: runningApplications is cached by AppKit.
    public func refresh() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = workspace.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ownPID && !$0.isTerminated }
            .map(Self.info(from:))
        if apps != broadcaster.latest { broadcaster.publish(apps) }
    }

    static func info(from app: NSRunningApplication) -> RunningAppInfo {
        RunningAppInfo(processID: app.processIdentifier, bundleIdentifier: app.bundleIdentifier,
                       name: app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "App",
                       path: app.bundleURL?.path, isActive: app.isActive, isHidden: app.isHidden,
                       launchDate: app.launchDate, isFinishedLaunching: app.isFinishedLaunching)
    }
}
