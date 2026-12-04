import Foundation

/// A handle returned by observable services. Calling `cancel()` (or letting the
/// handle deinit) stops delivery. Platform-neutral replacement for Combine's
/// `AnyCancellable` so that core contracts compile on every platform.
public final class Subscription: Hashable, @unchecked Sendable {
    private var onCancel: (() -> Void)?
    private let lock = NSLock()

    public init(_ onCancel: @escaping () -> Void) { self.onCancel = onCancel }
    deinit { cancel() }

    public func cancel() {
        lock.lock(); let c = onCancel; onCancel = nil; lock.unlock()
        c?()
    }

    public func store(in set: inout Set<Subscription>) { set.insert(self) }

    public static func == (l: Subscription, r: Subscription) -> Bool { l === r }
    public func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
}

/// A thread-safe multi-subscriber broadcaster used by service implementations.
public final class Broadcaster<Value>: @unchecked Sendable {
    private var handlers: [UUID: (Value) -> Void] = [:]
    private let lock = NSLock()
    public private(set) var latest: Value?

    public init(initial: Value? = nil) { latest = initial }

    /// Registers a handler. If a value was already published, it is delivered immediately.
    public func subscribe(replay: Bool = true, _ handler: @escaping (Value) -> Void) -> Subscription {
        let id = UUID()
        lock.lock(); handlers[id] = handler; let current = latest; lock.unlock()
        if replay, let current { handler(current) }
        return Subscription { [weak self] in
            guard let self else { return }
            self.lock.lock(); self.handlers[id] = nil; self.lock.unlock()
        }
    }

    public func publish(_ value: Value) {
        lock.lock(); latest = value; let hs = Array(handlers.values); lock.unlock()
        hs.forEach { $0(value) }
    }

    public var subscriberCount: Int { lock.lock(); defer { lock.unlock() }; return handlers.count }
}
