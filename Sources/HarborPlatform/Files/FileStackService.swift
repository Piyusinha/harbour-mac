import Foundation
import HarborCore

/// Lists and watches file stacks (e.g. ~/Downloads).
public final class FileStackService: FileStackProviding {
    private let fileManager: FileManager
    private let queue = DispatchQueue(label: "app.harbor.stacks", qos: .utility)
    private var watchers: [String: (watcher: DirectoryWatcher, broadcaster: Broadcaster<[FileEntry]>)] = [:]
    private let lock = NSLock()

    static let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .addedToDirectoryDateKey,
                                         .contentModificationDateKey, .localizedTypeDescriptionKey, .isPackageKey]

    public init(fileManager: FileManager = .default) { self.fileManager = fileManager }

    public func contents(of stack: FileStack) throws -> [FileEntry] {
        let path = FileStackSorter.expand(path: stack.path)
        let urls = try fileManager.contentsOfDirectory(at: URL(fileURLWithPath: path, isDirectory: true),
                                                       includingPropertiesForKeys: Self.keys, options: [.skipsHiddenFiles])
        let entries = urls.map { url -> FileEntry in
            let v = try? url.resourceValues(forKeys: Set(Self.keys))
            // Packages (.app, .bundle) behave like files.
            let isDir = (v?.isDirectory ?? false) && !(v?.isPackage ?? false)
            return FileEntry(path: url.path, name: url.lastPathComponent, isDirectory: isDir,
                             size: UInt64(v?.fileSize ?? 0), dateAdded: v?.addedToDirectoryDate,
                             dateModified: v?.contentModificationDate, kind: v?.localizedTypeDescription)
        }
        return FileStackSorter.sorted(entries, by: stack.sort, limit: stack.maxItems)
    }

    public func subscribe(to stack: FileStack, _ handler: @escaping ([FileEntry]) -> Void) -> HarborSubscription {
        let path = FileStackSorter.expand(path: stack.path)
        let key = "\(path)|\(stack.sort.rawValue)|\(stack.maxItems)"
        lock.lock()
        let entry: (watcher: DirectoryWatcher, broadcaster: Broadcaster<[FileEntry]>)
        if let existing = watchers[key] {
            entry = existing
        } else {
            let b = Broadcaster<[FileEntry]>()
            let w = DirectoryWatcher(path: path, queue: queue) { [weak self, weak b] in
                guard let self, let b else { return }
                // Downloads in progress touch the folder many times; only real list changes reach the UI.
                b.publishIfChanged((try? self.contents(of: stack)) ?? [])
            }
            w.start()
            entry = (w, b)
            watchers[key] = entry
            queue.async { [weak self] in b.publishIfChanged((try? self?.contents(of: stack)) ?? []) }
        }
        lock.unlock()

        let inner = entry.broadcaster.subscribe(handler)
        return HarborSubscription { [weak self] in
            inner.cancel()
            guard let self else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            if let e = self.watchers[key], e.broadcaster.subscriberCount == 0 {
                e.watcher.stop()
                self.watchers[key] = nil
            }
        }
    }
}
