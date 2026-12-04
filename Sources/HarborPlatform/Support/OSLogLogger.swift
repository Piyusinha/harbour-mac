import Foundation
import os
import HarborCore

/// `HarborLogger` backed by the unified logging system (`os.Logger`).
/// View logs with: `log stream --predicate 'subsystem == "app.harbor"'`.
public final class OSLogLogger: HarborLogger, @unchecked Sendable {
    private let subsystem: String
    private var loggers: [String: Logger] = [:]
    private let lock = NSLock()

    public init(subsystem: String = "app.harbor") { self.subsystem = subsystem }

    private func logger(for category: String) -> Logger {
        lock.lock(); defer { lock.unlock() }
        if let l = loggers[category] { return l }
        let l = Logger(subsystem: subsystem, category: category)
        loggers[category] = l
        return l
    }

    public func log(_ level: LogLevel, _ message: @autoclosure () -> String, category: String) {
        let text = message()
        let l = logger(for: category)
        switch level {
        case .debug: l.debug("\(text, privacy: .public)")
        case .info: l.info("\(text, privacy: .public)")
        case .warning: l.warning("\(text, privacy: .public)")
        case .error: l.error("\(text, privacy: .public)")
        }
    }
}
