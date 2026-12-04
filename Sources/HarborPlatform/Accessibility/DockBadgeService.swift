import AppKit
import ApplicationServices
import HarborCore

/// Reads app badges ("3", "•") from the (hidden) system Dock through
/// Accessibility. There is no public API for other apps' badges; the system
/// Dock exposes them as `AXStatusLabel` on each `AXApplicationDockItem`.
///
/// Polls every `interval` seconds on a background queue, but only while at
/// least one subscriber exists, the user is present (not asleep/locked), and
/// Accessibility is granted. While every dock is auto-hidden it polls 5× less
/// often and polls once immediately when a dock reappears.
/// Attention (bouncing) is not exposed by the Dock; `attention` stays empty
/// unless a future macOS adds it.
///
/// Cost per poll: one AX round trip for the Dock's lists, one per list for its
/// tiles, and one batched read (subrole, URL, status label) per tile.
public final class DockBadgeService: BadgeProviding {
    private let broadcaster = Broadcaster<([String: String], Set<String>)>(initial: ([:], []))
    private let queue = DispatchQueue(label: "app.harbor.badges", qos: .utility)
    private let interval: TimeInterval
    private lazy var poller = AdaptivePollTimer(queue: queue) { [weak self] in self?.poll() }
    private var activity: HarborSubscription?
    private var bundleIDCache: [String: String] = [:]   // queue-confined
    private var dockPID: pid_t?                          // queue-confined

    public init(interval: TimeInterval = 3) {
        self.interval = interval
        activity = ActivityMonitor.shared.subscribe { [weak self] _ in self?.reschedule() }
    }

    public var badges: [String: String] { broadcaster.latest?.0 ?? [:] }
    public var attention: Set<String> { broadcaster.latest?.1 ?? [] }

    public func subscribe(_ handler: @escaping ([String: String], Set<String>) -> Void) -> HarborSubscription {
        SystemActivityObserver.shared.startIfNeeded()
        let inner = broadcaster.subscribe { handler($0.0, $0.1) }
        reschedule()
        return HarborSubscription { [weak self] in
            inner.cancel()
            self?.reschedule()
        }
    }

    private func reschedule() {
        queue.async { [weak self] in
            guard let self else { return }
            let wanted = PollPolicy.interval(base: self.interval, subscribers: self.broadcaster.subscriberCount,
                                             activity: ActivityMonitor.shared.state, whenHidden: .slowDown(factor: 5))
            self.poller.set(interval: wanted)
        }
    }

    private static let tileAttributes = [kAXSubroleAttribute as String, kAXURLAttribute as String, "AXStatusLabel"]

    private func poll() {
        guard AXIsProcessTrusted(), let pid = systemDockPID() else { return }
        let app = AXElement.application(pid: pid)
        app.setMessagingTimeout(0.5)
        // Dock AX tree: application → AXList (one per section) → AXDockItem tiles.
        let tiles = app.children.flatMap { $0.children }.map { tile -> DockTileSnapshot in
            let v = tile.attributes(Self.tileAttributes)
            let url = (v[1] as? URL)?.absoluteString ?? (v[1] as? NSURL)?.absoluteString ?? (v[1] as? String)
            return DockTileSnapshot(subrole: v[0] as? String, title: nil, url: url, statusLabel: v[2] as? String)
        }
        let badges = DockTileParsing.badges(from: tiles) { [weak self] path in self?.bundleID(forPath: path) }
        if broadcaster.latest?.0 != badges { broadcaster.publish((badges, [])) }
    }

    /// The Dock's pid, cached until it restarts.
    private func systemDockPID() -> pid_t? {
        if let pid = dockPID, kill(pid, 0) == 0 { return pid }
        dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        return dockPID
    }

    private func bundleID(forPath path: String) -> String? {
        if let id = bundleIDCache[path] { return id }
        let id = Bundle(path: path)?.bundleIdentifier
        if let id { bundleIDCache[path] = id }
        return id
    }
}
