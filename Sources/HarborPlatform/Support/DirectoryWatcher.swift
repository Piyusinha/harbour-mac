import Foundation

/// Watches one directory for changes with a kqueue-backed `DispatchSource`
/// and calls `onChange` (debounced) on `queue`.
public final class DirectoryWatcher {
    private let path: String
    private let queue: DispatchQueue
    private let debounce: TimeInterval
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private var pending: DispatchWorkItem?

    public init(path: String, queue: DispatchQueue, debounce: TimeInterval = 0.3, onChange: @escaping () -> Void) {
        self.path = path; self.queue = queue; self.debounce = debounce; self.onChange = onChange
    }

    deinit { stop() }

    /// Returns false when the directory can't be opened (missing or no permission).
    @discardableResult
    public func start() -> Bool {
        stop()
        fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return false }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename, .extend, .attrib], queue: queue)
        src.setEventHandler { [weak self] in self?.schedule() }
        let descriptor = fd
        src.setCancelHandler { close(descriptor) }
        source = src
        src.resume()
        return true
    }

    public func stop() {
        pending?.cancel()
        source?.cancel()
        source = nil
        fd = -1
    }

    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = work
        queue.asyncAfter(deadline: .now() + debounce, execute: work)
    }
}
