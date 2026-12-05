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
    /// The APFS size check works, so polling is one `lstat` (queue-confined).
    private var statWorks = false
    private var activity: HarborSubscription?
    /// Polling the Trash's size is one `lstat`; asking Finder (non-APFS) spawns `osascript`.
    static let statInterval: TimeInterval = 3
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
            self.fallbackPoller.set(interval: PollPolicy.interval(base: self.statWorks ? Self.statInterval : Self.fallbackInterval, subscribers: self.broadcaster.subscriberCount,
                                                                  activity: ActivityMonitor.shared.state, whenHidden: .slowDown(factor: 2)))
        }
    }

    private func start() {
        let w = DirectoryWatcher(path: trashPath, queue: queue) { [weak self] in self?.refresh() }
        if w.start(), readDirectory() != nil {
            watcher = w
            refresh()
        } else {
            // Without Full Disk Access ~/.Trash can't be listed or watched;
            // `entryCountWithoutListing` still works, so poll it (cheap).
            usesFallback = true
            statWorks = entryCountWithoutListing() != nil
            refresh()
            reschedule()
        }
    }

    /// The number of entries in ~/.Trash, read without listing it (which needs
    /// Full Disk Access): on APFS a directory's size is 64 bytes plus 32 per
    /// entry. Finder's own bookkeeping files are subtracted when present
    /// (looking up a known name is allowed). Nil when the volume isn't APFS.
    func entryCountWithoutListing() -> Int? {
        var st = stat()
        guard lstat(trashPath, &st) == 0 else { return nil }
        var fs = statfs()
        guard statfs(trashPath, &fs) == 0 else { return nil }
        let type = withUnsafeBytes(of: fs.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard type == "apfs", st.st_size >= 64, (st.st_size - 64) % 32 == 0 else { return nil }
        let entries = Int((st.st_size - 64) / 32)
        let bookkeeping = [".DS_Store", ".localized"].filter { name in
            var child = stat()
            return lstat((trashPath as NSString).appendingPathComponent(name), &child) == 0
        }.count
        return max(0, entries - bookkeeping)
    }

    private func readDirectory() -> [String]? {
        guard let items = try? fileManager.contentsOfDirectory(atPath: trashPath) else { return nil }
        return items.filter { $0 != ".DS_Store" && $0 != ".localized" }
    }

    private func refresh() {
        let full: Bool
        if let items = readDirectory() {
            full = !items.isEmpty
        } else if let count = entryCountWithoutListing() {
            full = count > 0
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

    /// Opens Finder's Trash window, as the system Dock does. Opening the
    /// ~/.Trash folder by path instead shows it as a plain folder inside your
    /// home folder (column view with Home on the left), so Finder is asked to
    /// open its Trash (Automation permission for Finder, asked once); the path
    /// is the fallback when that's refused.
    public func openTrash() {
        let path = trashPath
        queue.async {
            let script = "tell application \"Finder\"\nactivate\nopen trash\nend tell"
            if let r = try? ProcessRunner.appleScript(script, timeout: 10), r.succeeded { return }
            DispatchQueue.main.async { NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true)) }
        }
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
