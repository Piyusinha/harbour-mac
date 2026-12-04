import Foundation

/// Raw window facts gathered from CGWindowList / AX before filtering.
public struct RawWindow: Hashable, Sendable {
    public var windowID: UInt32
    public var processID: Int32
    public var title: String
    public var frame: HarborRect
    public var layer: Int
    public var alpha: Double
    public var isOnScreen: Bool
    public var isMinimized: Bool
    /// AXSubrole when known ("AXStandardWindow", "AXDialog", "AXFloatingWindow"...).
    public var subrole: String?

    public init(windowID: UInt32, processID: Int32, title: String, frame: HarborRect, layer: Int = 0, alpha: Double = 1,
                isOnScreen: Bool = true, isMinimized: Bool = false, subrole: String? = nil) {
        self.windowID = windowID; self.processID = processID; self.title = title; self.frame = frame; self.layer = layer
        self.alpha = alpha; self.isOnScreen = isOnScreen; self.isMinimized = isMinimized; self.subrole = subrole
    }
}

/// Decides which windows are "real" user windows worth previewing.
/// Heuristics follow what window switchers commonly do: normal layer only,
/// visible, not tiny, standard/dialog subroles.
public enum WindowFiltering {
    public static let minimumSide: Double = 60
    public static let acceptedSubroles: Set<String> = ["AXStandardWindow", "AXDialog"]

    public static func isUserWindow(_ w: RawWindow) -> Bool {
        guard w.layer == 0, w.alpha > 0.01 else { return false }
        if let s = w.subrole, !acceptedSubroles.contains(s) { return false }
        if w.isMinimized { return true }
        return w.frame.width >= minimumSide && w.frame.height >= minimumSide
    }

    /// Filters and orders windows: on-screen first (front-to-back order preserved),
    /// minimized last, de-duplicated by window id.
    public static func userWindows(_ raw: [RawWindow]) -> [WindowInfo] {
        var seen = Set<UInt32>()
        let filtered = raw.filter { isUserWindow($0) && seen.insert($0.windowID).inserted }
        let visible = filtered.filter { !$0.isMinimized }
        let minimized = filtered.filter { $0.isMinimized }
        return (visible + minimized).map {
            WindowInfo(windowID: $0.windowID, processID: $0.processID, title: $0.title.isEmpty ? "Untitled" : $0.title,
                       frame: $0.frame, isMinimized: $0.isMinimized, isOnScreen: $0.isOnScreen)
        }
    }

    /// Size that fits `source` inside `maxSize`, preserving aspect ratio, never upscaling.
    public static func fittedSize(source: (width: Double, height: Double), max: (width: Double, height: Double)) -> (width: Double, height: Double) {
        guard source.width > 0, source.height > 0 else { return (0, 0) }
        let scale = Swift.min(1, Swift.min(max.width / source.width, max.height / source.height))
        return ((source.width * scale).rounded(), (source.height * scale).rounded())
    }
}

/// A tiny thread-safe LRU cache with per-entry expiry (window thumbnails, icons).
public final class ExpiringLRUCache<Key: Hashable, Value>: @unchecked Sendable {
    private struct Entry { var value: Value; var expires: Date }
    private var storage: [Key: Entry] = [:]
    private var order: [Key] = []
    private let lock = NSLock()
    public let capacity: Int
    public let lifetime: TimeInterval
    private let clock: HarborClock

    public init(capacity: Int, lifetime: TimeInterval, clock: HarborClock = SystemClock()) {
        self.capacity = max(1, capacity); self.lifetime = lifetime; self.clock = clock
    }

    public func value(for key: Key) -> Value? {
        lock.lock(); defer { lock.unlock() }
        guard let e = storage[key] else { return nil }
        guard e.expires > clock.now else { storage[key] = nil; order.removeAll { $0 == key }; return nil }
        touch(key)
        return e.value
    }

    public func set(_ value: Value, for key: Key) {
        lock.lock(); defer { lock.unlock() }
        storage[key] = Entry(value: value, expires: clock.now.addingTimeInterval(lifetime))
        touch(key)
        while order.count > capacity { let old = order.removeFirst(); storage[old] = nil }
    }

    public func removeAll() { lock.lock(); storage.removeAll(); order.removeAll(); lock.unlock() }
    public var count: Int { lock.lock(); defer { lock.unlock() }; return storage.count }

    private func touch(_ key: Key) { order.removeAll { $0 == key }; order.append(key) }
}
