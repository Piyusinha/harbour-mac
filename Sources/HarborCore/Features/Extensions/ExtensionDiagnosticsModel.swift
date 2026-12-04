import Foundation

// MARK: - Per-extension log

/// Where a log line came from.
public enum ExtensionLogSource: String, Codable, CaseIterable, Hashable, Sendable {
    /// `context.logger` (native) and Harbor's own messages about the extension.
    case logger
    /// A script's standard error.
    case stderr
    /// A web widget's `console.*`, uncaught errors and `harbor.log`.
    case console
}

public struct ExtensionLogEntry: Hashable, Sendable {
    public var date: Date
    public var level: LogLevel
    public var source: ExtensionLogSource
    public var message: String

    public init(date: Date, level: LogLevel, source: ExtensionLogSource, message: String) {
        self.date = date; self.level = level; self.source = source; self.message = message
    }
}

/// A fixed-size ring buffer of one extension's log lines, shown in the
/// developer log panel. Inspired by SwiftBar's per-plugin debug events (MIT),
/// but bounded so a chatty extension can't grow Harbor's memory.
public struct ExtensionLogBuffer: Hashable, Sendable {
    public static let defaultCapacity = 500
    /// Longer messages are cut (with "…") so one huge line can't fill the panel.
    public static let maxMessageLength = 2_000

    public let capacity: Int
    private var storage: [ExtensionLogEntry] = []
    private var head = 0
    /// Lines dropped because the buffer was full (since the last clear).
    public private(set) var droppedCount = 0

    public init(capacity: Int = ExtensionLogBuffer.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public var count: Int { storage.count }
    public var isEmpty: Bool { storage.isEmpty }

    /// Oldest first.
    public var entries: [ExtensionLogEntry] {
        storage.count < capacity ? storage : Array(storage[head...] + storage[..<head])
    }

    public mutating func append(_ entry: ExtensionLogEntry) {
        var e = entry
        if e.message.count > Self.maxMessageLength { e.message = String(e.message.prefix(Self.maxMessageLength)) + "…" }
        if storage.count < capacity {
            storage.append(e)
        } else {
            storage[head] = e
            head = (head + 1) % capacity
            droppedCount += 1
        }
    }

    /// Appends each non-empty line of `text` as its own entry (script stderr).
    public mutating func appendLines(_ text: String, date: Date, level: LogLevel, source: ExtensionLogSource) {
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { append(ExtensionLogEntry(date: date, level: level, source: source, message: trimmed)) }
        }
    }

    public mutating func clear() {
        storage.removeAll()
        head = 0
        droppedCount = 0
    }

    /// Plain text for Copy: `12:04:05.120 [stderr] warning: message`, one line per entry.
    public func formatted(timeZone: TimeZone = .current) -> String {
        var lines = entries.map { Self.line($0, timeZone: timeZone) }
        if droppedCount > 0 { lines.insert("(\(droppedCount) older lines dropped)", at: 0) }
        return lines.joined(separator: "\n")
    }

    public static func line(_ e: ExtensionLogEntry, timeZone: TimeZone = .current) -> String {
        "\(timestamp(e.date, timeZone: timeZone)) [\(e.source.rawValue)] \(levelName(e.level)): \(e.message)"
    }

    public static func levelName(_ level: LogLevel) -> String {
        switch level { case .debug: return "debug"; case .info: return "info"; case .warning: return "warning"; case .error: return "error" }
    }

    /// `HH:mm:ss.SSS`, without DateFormatter (cheap, and identical on every platform).
    public static func timestamp(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let ms = min(999, ((c.nanosecond ?? 0) + 500) / 1_000_000)   // +0.5 µs absorbs binary rounding
        func pad(_ v: Int, _ width: Int) -> String { let s = String(v); return String(repeating: "0", count: max(0, width - s.count)) + s }
        return "\(pad(c.hour ?? 0, 2)):\(pad(c.minute ?? 0, 2)):\(pad(c.second ?? 0, 2)).\(pad(ms, 3))"
    }

    /// Maps a web console method name to a level (`log`/`info` → info, `debug`, `warn`, `error`).
    public static func level(forConsoleMethod method: String) -> LogLevel {
        switch method.lowercased() {
        case "debug", "trace": return .debug
        case "warn", "warning": return .warning
        case "error", "assert": return .error
        default: return .info
        }
    }
}

// MARK: - Reload toast

/// The small HUD near the dock that confirms a developer-mode reload
/// ("Reloaded World Clock in 0.9 s") or reports a failure.
public struct ExtensionToast: Hashable, Identifiable, Sendable {
    public enum Outcome: Hashable, Sendable {
        case reloaded(duration: TimeInterval)
        case failed(String)
        /// Harbor turned the extension off after repeated failures.
        case stopped(String)
    }

    public var id: UUID
    public var extensionID: String
    public var extensionName: String
    public var outcome: Outcome

    public init(id: UUID = UUID(), extensionID: String, extensionName: String, outcome: Outcome) {
        self.id = id; self.extensionID = extensionID; self.extensionName = extensionName; self.outcome = outcome
    }

    public var isError: Bool { if case .reloaded = outcome { return false }; return true }

    public var title: String {
        switch outcome {
        case .reloaded(let d): return "Reloaded \(extensionName) in \(Self.formatDuration(d))"
        case .failed: return "Couldn't reload \(extensionName)"
        case .stopped: return "Turned off \(extensionName)"
        }
    }

    /// Second line for errors (nil on success).
    public var detail: String? {
        switch outcome {
        case .reloaded: return nil
        case .failed(let message), .stopped(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return trimmed.count > 140 ? String(trimmed.prefix(140)) + "…" : trimmed
        }
    }

    public var symbolName: String {
        switch outcome {
        case .reloaded: return "arrow.clockwise.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .stopped: return "power.circle.fill"
        }
    }

    /// How long the HUD stays up: errors longer, so they can be read.
    public var displayDuration: TimeInterval { isError ? 5 : 2.2 }

    /// "0.9 s", "12 s", "120 ms" for very fast reloads.
    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 0.1 { return "\(max(1, Int((s * 1000).rounded()))) ms" }
        if s < 10 {
            let tenths = Int((s * 10).rounded())
            return "\(tenths / 10).\(tenths % 10) s"
        }
        return "\(Int(s.rounded())) s"
    }

    /// Where the HUD goes: centred along the dock, `gap` points beyond the dock's
    /// inner edge (above a bottom dock, beside a side dock). AppKit coordinates
    /// (origin bottom-left); `screen` is the display frame.
    public static func frame(screen: HarborRect, position: DockPosition, dockDepth: Double, edgeOffset: Double,
                             size: (width: Double, height: Double), gap: Double = 12) -> HarborRect {
        let inset = max(0, dockDepth) + max(0, edgeOffset) + gap
        let w = min(size.width, screen.width), h = min(size.height, screen.height)
        switch position {
        case .bottom:
            return HarborRect(x: screen.minX + (screen.width - w) / 2, y: min(screen.minY + inset, screen.maxY - h), width: w, height: h)
        case .left:
            return HarborRect(x: min(screen.minX + inset, screen.maxX - w), y: screen.minY + (screen.height - h) / 2, width: w, height: h)
        case .right:
            return HarborRect(x: max(screen.minX, screen.maxX - inset - w), y: screen.minY + (screen.height - h) / 2, width: w, height: h)
        }
    }
}
