import AppKit
import HarborCore

/// Trash state (empty/full), moving files to the Trash and emptying it.
///
/// Listing `~/.Trash` may need Full Disk Access on recent macOS. When the
/// directory can't be read, the service falls back to asking Finder
/// (`count items of trash`, needs Automation permission, spawns `osascript`)
/// every 60 s, only while something is subscribed and the user is present.
public final class TrashService: TrashProviding {
    private let broadcaster = Broadcaster<Bool>(initial: false)
    private let queue = DispatchQueue(label: "app.harbor.trash", qos: .utility)
    private let trashPath: String
    private var watcher: DirectoryWatcher?
    private lazy var fallbackPoller = AdaptivePollTimer(queue: queue) { [weak self] in self?.refresh() }
    private var usesFallback = false              // queue-confined
    private var activity: HarborSubscription?
    static let fallbackInterval: TimeInterval = 60
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        trashPath = (NSHomeDirectory() as NSString).appendingPathComponent(".Trash")
        queue.async { [weak self] in self?.start() }
        activity = ActivityMonitor.shared.subscribe { [weak self] _ in self?.reschedule() }
    }

    deinit { watcher?.stop() }

    public var isFull: Bool { broadcaster.latest ?? false }

    public func subscribe(_ handler: @escaping (Bool) -> Void) -> HarborSubscription {
        SystemActivityObserver.shared.startIfNeeded()
        let inner = broadcaster.subscribe(handler)
        reschedule()
        return HarborSubscription { [weak self] in inner.cancel(); self?.reschedule() }
    }

    /// Only the Finder fallback polls; the kqueue watcher costs nothing while idle.
    private func reschedule() {
        queue.async { [weak self] in
            guard let self, self.usesFallback else { return }
            // Trash state matters when the dock is next seen: keep polling (slowly) while hidden.
            self.fallbackPoller.set(interval: PollPolicy.interval(base: Self.fallbackInterval, subscribers: self.broadcaster.subscriberCount,
                                                                  activity: ActivityMonitor.shared.state, whenHidden: .slowDown(factor: 2)))
        }
    }

    private func start() {
        let w = DirectoryWatcher(path: trashPath, queue: queue) { [weak self] in self?.refresh() }
        if w.start(), readDirectory() != nil {
            watcher = w
            refresh()
        } else {
            usesFallback = true
            reschedule()
        }
    }

    private func readDirectory() -> [String]? {
        guard let items = try? fileManager.contentsOfDirectory(atPath: trashPath) else { return nil }
        return items.filter { $0 != ".DS_Store" && $0 != ".localized" }
    }

    private func refresh() {
        let full: Bool
        if let items = readDirectory() {
            full = !items.isEmpty
        } else if let result = try? ProcessRunner.appleScript("tell application \"Finder\" to count items of trash"), result.succeeded {
            full = (Int(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) > 0
        } else {
            return
        }
        broadcaster.publishIfChanged(full)
    }

    public func moveToTrash(_ paths: [String]) throws {
        for p in paths {
            try fileManager.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil)
        }
        broadcaster.publishIfChanged(true)
        queue.async { [weak self] in self?.refresh() }
    }

    public func openTrash() {
        NSWorkspace.shared.open(URL(fileURLWithPath: trashPath, isDirectory: true))
    }

    /// Asks Finder to empty the Trash (Finder shows its own confirmation unless
    /// the user disabled it). Requires Automation permission for Finder.
    public func emptyTrash() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                do {
                    let r = try ProcessRunner.appleScript("tell application \"Finder\" to empty trash", timeout: 120)
                    if r.succeeded {
                        self?.refresh()
                        cont.resume()
                    } else {
                        cont.resume(throwing: TrashError.finderRefused(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)))
                    }
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    public enum TrashError: Error, LocalizedError {
        case finderRefused(String)
        public var errorDescription: String? {
            switch self { case .finderRefused(let m): return "Finder couldn't empty the Trash. \(m)" }
        }
    }
}
