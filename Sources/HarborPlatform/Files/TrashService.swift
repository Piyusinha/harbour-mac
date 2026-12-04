import AppKit
import HarborCore

/// Trash state (empty/full), moving files to the Trash and emptying it.
///
/// Listing `~/.Trash` may need Full Disk Access on recent macOS. When the
/// directory can't be read, the service falls back to asking Finder
/// (`count items of trash`, needs Automation permission) every 30 s.
public final class TrashService: TrashProviding {
    private let broadcaster = Broadcaster<Bool>(initial: false)
    private let queue = DispatchQueue(label: "app.harbor.trash", qos: .utility)
    private let trashPath: String
    private var watcher: DirectoryWatcher?
    private var fallbackTimer: DispatchSourceTimer?
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        trashPath = (NSHomeDirectory() as NSString).appendingPathComponent(".Trash")
        queue.async { [weak self] in self?.start() }
    }

    deinit {
        watcher?.stop()
        fallbackTimer?.cancel()
    }

    public var isFull: Bool { broadcaster.latest ?? false }

    public func subscribe(_ handler: @escaping (Bool) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }

    private func start() {
        let w = DirectoryWatcher(path: trashPath, queue: queue) { [weak self] in self?.refresh() }
        if w.start(), readDirectory() != nil {
            watcher = w
            refresh()
        } else {
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: 30)
            t.setEventHandler { [weak self] in self?.refresh() }
            fallbackTimer = t
            t.resume()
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
        if full != broadcaster.latest { broadcaster.publish(full) }
    }

    public func moveToTrash(_ paths: [String]) throws {
        for p in paths {
            try fileManager.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil)
        }
        broadcaster.publish(true)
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
