import Foundation

/// Abstracts "now" so time-based logic (timers, auto-hide, pets) is testable.
public protocol HarborClock: Sendable {
    var now: Date { get }
}

public struct SystemClock: HarborClock {
    public init() {}
    public var now: Date { Date() }
}

/// A manually advanced clock for tests and previews.
public final class ManualClock: HarborClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    public init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = start }
    public var now: Date { lock.lock(); defer { lock.unlock() }; return current }
    public func advance(by seconds: TimeInterval) { lock.lock(); current += seconds; lock.unlock() }
    public func set(_ date: Date) { lock.lock(); current = date; lock.unlock() }
}
