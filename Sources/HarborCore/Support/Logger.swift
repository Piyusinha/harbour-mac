import Foundation

public enum LogLevel: Int, Comparable, Codable, Sendable {
    case debug, info, warning, error
    public static func < (l: LogLevel, r: LogLevel) -> Bool { l.rawValue < r.rawValue }
}

/// Minimal logging abstraction. The macOS app plugs in an `os.Logger` backed
/// implementation; tests use `MemoryLogger`.
public protocol HarborLogger: Sendable {
    func log(_ level: LogLevel, _ message: @autoclosure () -> String, category: String)
}

public extension HarborLogger {
    func debug(_ m: @autoclosure () -> String, category: String = "harbor") { log(.debug, m(), category: category) }
    func info(_ m: @autoclosure () -> String, category: String = "harbor") { log(.info, m(), category: category) }
    func warning(_ m: @autoclosure () -> String, category: String = "harbor") { log(.warning, m(), category: category) }
    func error(_ m: @autoclosure () -> String, category: String = "harbor") { log(.error, m(), category: category) }
}

public struct PrintLogger: HarborLogger {
    public var minimumLevel: LogLevel
    public init(minimumLevel: LogLevel = .info) { self.minimumLevel = minimumLevel }
    public func log(_ level: LogLevel, _ message: @autoclosure () -> String, category: String) {
        guard level >= minimumLevel else { return }
        print("[\(category)] \(level): \(message())")
    }
}

public final class MemoryLogger: HarborLogger, @unchecked Sendable {
    private let lock = NSLock()
    public private(set) var entries: [(LogLevel, String, String)] = []
    public init() {}
    public func log(_ level: LogLevel, _ message: @autoclosure () -> String, category: String) {
        let m = message()
        lock.lock(); entries.append((level, m, category)); lock.unlock()
    }
}
