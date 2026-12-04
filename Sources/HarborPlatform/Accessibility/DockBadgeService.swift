import AppKit
import ApplicationServices
import HarborCore

/// Reads app badges ("3", "•") from the (hidden) system Dock through
/// Accessibility. There is no public API for other apps' badges; the system
/// Dock exposes them as `AXStatusLabel` on each `AXApplicationDockItem`.
///
/// Polls every `interval` seconds on a background queue, but only while at
/// least one subscriber exists, and only when Accessibility is granted.
/// Attention (bouncing) is not exposed by the Dock; `attention` stays empty
/// unless a future macOS adds it.
public final class DockBadgeService: BadgeProviding {
    private let broadcaster = Broadcaster<([String: String], Set<String>)>(initial: ([:], []))
    private let queue = DispatchQueue(label: "app.harbor.badges", qos: .utility)
    private let interval: TimeInterval
    private var timer: DispatchSourceTimer?
    private var bundleIDCache: [String: String] = [:]
    private let lock = NSLock()

    public init(interval: TimeInterval = 2) { self.interval = interval }

    deinit { timer?.cancel() }

    public var badges: [String: String] { broadcaster.latest?.0 ?? [:] }
    public var attention: Set<String> { broadcaster.latest?.1 ?? [] }

    public func subscribe(_ handler: @escaping ([String: String], Set<String>) -> Void) -> HarborSubscription {
        let inner = broadcaster.subscribe { handler($0.0, $0.1) }
        startIfNeeded()
        return HarborSubscription { [weak self] in
            inner.cancel()
            self?.stopIfUnused()
        }
    }

    private func startIfNeeded() {
        lock.lock(); defer { lock.unlock() }
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(300))
        t.setEventHandler { [weak self] in self?.poll() }
        timer = t
        t.resume()
    }

    private func stopIfUnused() {
        lock.lock(); defer { lock.unlock() }
        guard broadcaster.subscriberCount == 0 else { return }
        timer?.cancel(); timer = nil
    }

    private func poll() {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        let app = AXElement.application(pid: dock.processIdentifier)
        app.setMessagingTimeout(0.5)
        // Dock AX tree: application → AXList (one per section) → AXDockItem tiles.
        let tiles = app.children.flatMap { $0.children }.map { tile in
            DockTileSnapshot(subrole: tile.subrole, title: tile.title, url: tile.url?.absoluteString,
                             statusLabel: tile.attribute("AXStatusLabel", as: String.self),
                             isRunning: tile.attribute("AXIsApplicationRunning", as: Bool.self))
        }
        let badges = DockTileParsing.badges(from: tiles) { [weak self] path in self?.bundleID(forPath: path) }
        if broadcaster.latest?.0 != badges { broadcaster.publish((badges, [])) }
    }

    private func bundleID(forPath path: String) -> String? {
        if let id = bundleIDCache[path] { return id }
        let id = Bundle(path: path)?.bundleIdentifier
        if let id { bundleIDCache[path] = id }
        return id
    }
}
