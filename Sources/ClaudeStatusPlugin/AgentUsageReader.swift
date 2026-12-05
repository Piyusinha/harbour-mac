import Foundation
import HarborCore

/// Usage the agents leave in their own files (no network, no credentials).
public struct AgentUsage: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        /// "5 h", "Week".
        public var label: String
        /// 0...100
        public var usedPercent: Double
        public var resetsAt: Date?
    }

    /// Claude Code tokens since midnight (input, output and cache writes; not cache re-reads), from transcripts.
    public var claudeTokensToday: Int?
    /// The same since the 1st of the month.
    public var claudeTokensMonth: Int?
    /// Today's tokens per model ("Opus 5.5"), largest first.
    public var claudeModelsToday: [(name: String, tokens: Int)] = []
    /// Codex tokens today (all of today's sessions).
    public var codexTokensToday: Int?
    /// Codex's rate-limit windows from its newest session log.
    public var codexWindows: [Window] = []
    /// When Codex last wrote them.
    public var codexAsOf: Date?
    /// Context size per transcript path (the latest request's prompt tokens).
    public var contextTokens: [String: Int] = [:]

    public init() {}

    public static func == (a: AgentUsage, b: AgentUsage) -> Bool {
        a.claudeTokensToday == b.claudeTokensToday && a.claudeTokensMonth == b.claudeTokensMonth
            && a.claudeModelsToday.map(\.name) == b.claudeModelsToday.map(\.name)
            && a.claudeModelsToday.map(\.tokens) == b.claudeModelsToday.map(\.tokens)
            && a.codexTokensToday == b.codexTokensToday && a.codexWindows == b.codexWindows
            && a.codexAsOf == b.codexAsOf && a.contextTokens == b.contextTokens
    }

    /// "claude-opus-5-5" → "Opus 5.5".
    public static func modelName(_ id: String) -> String {
        var parts = id.replacingOccurrences(of: "claude-", with: "").split(separator: "-").map(String.init)
        guard !parts.isEmpty else { return id }
        // Drop a trailing date stamp ("20250514").
        if let last = parts.last, last.count == 8, Int(last) != nil { parts.removeLast() }
        let family = parts.removeFirst().capitalized
        return parts.isEmpty ? family : family + " " + parts.joined(separator: ".")
    }
}

/// Reads `AgentUsage` from ~/.claude/projects/*/*.jsonl (Claude Code
/// transcripts: `message.usage`, deduplicated by message id + request id, as
/// ccusage does) and ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl (Codex:
/// `event_msg` / `token_count` lines with `rate_limits.primary/secondary`).
public enum AgentUsageReader {
    static let home = URL(fileURLWithPath: NSHomeDirectory())

    public static func read(transcripts: [String], now: Date = Date()) -> AgentUsage {
        var usage = AgentUsage()
        if let claude = claudeTotals(now: now) {
            usage.claudeTokensToday = claude.today
            usage.claudeTokensMonth = claude.month
            usage.claudeModelsToday = claude.models
        }
        usage.codexTokensToday = codexTokensToday(now: now)
        if let codex = codexLimits(now: now) { usage.codexWindows = codex.windows; usage.codexAsOf = codex.asOf }
        for path in transcripts {
            if let tokens = latestContextTokens(transcript: path) { usage.contextTokens[path] = tokens }
        }
        return usage
    }

    // MARK: Claude Code

    /// Per transcript file: tokens per day (start of day) and model, cached by
    /// size and modification date so a refresh only re-reads files that changed.
    private final class FileTotalsCache: @unchecked Sendable {
        struct Entry { var size: Int; var modified: Date; var days: [Date: [String: Int]] }
        private var entries: [String: Entry] = [:]
        private let lock = NSLock()
        func get(_ path: String) -> Entry? { lock.lock(); defer { lock.unlock() }; return entries[path] }
        func set(_ path: String, _ e: Entry) { lock.lock(); entries[path] = e; lock.unlock() }
    }
    private static let fileTotals = FileTotalsCache()

    static func claudeTotals(now: Date) -> (today: Int, month: Int, models: [(name: String, tokens: Int)])? {
        let fm = FileManager.default
        let cal = Calendar.current
        let roots = [home.appendingPathComponent(".claude/projects"), home.appendingPathComponent(".config/claude/projects")]
        let midnight = cal.startOfDay(for: now)
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? midnight
        var today = 0, month = 0, found = false
        var models: [String: Int] = [:]
        for root in roots {
            guard let projects = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
            found = true
            for project in projects {
                let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
                guard let files = try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: Array(keys)) else { continue }
                for file in files where file.pathExtension == "jsonl" {
                    guard let values = try? file.resourceValues(forKeys: keys), let modified = values.contentModificationDate,
                          modified >= monthStart else { continue }
                    let size = values.fileSize ?? 0
                    let days: [Date: [String: Int]]
                    if let cached = fileTotals.get(file.path), cached.size == size, cached.modified == modified {
                        days = cached.days
                    } else {
                        days = scanTranscript(file, since: monthStart)
                        fileTotals.set(file.path, .init(size: size, modified: modified, days: days))
                    }
                    for (day, byModel) in days where day >= monthStart {
                        let sum = byModel.values.reduce(0, +)
                        month += sum
                        if day >= midnight {
                            today += sum
                            for (m, t) in byModel { models[m, default: 0] += t }
                        }
                    }
                }
            }
        }
        guard found else { return nil }
        let ranked = models.map { (name: AgentUsage.modelName($0.key), tokens: $0.value) }.sorted { $0.tokens > $1.tokens }
        return (today, month, ranked)
    }

    /// Tokens per day and model in one transcript (input, output, cache writes),
    /// deduplicated by message id + request id as ccusage does.
    static func scanTranscript(_ file: URL, since start: Date) -> [Date: [String: Int]] {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return [:] }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        let cal = Calendar.current
        var out: [Date: [String: Int]] = [:]
        var seen = Set<String>()
        let marker = Data("\"usage\"".utf8)
        for line in data.split(separator: 0x0A) where line.count < 2_000_000 {
            guard line.range(of: marker) != nil,
                  let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let ts = obj["timestamp"] as? String,
                  let date = iso.date(from: ts) ?? isoPlain.date(from: ts), date >= start,
                  let message = obj["message"] as? [String: Any],
                  let u = message["usage"] as? [String: Any] else { continue }
            let key = "\(message["id"] as? String ?? "")|\(obj["requestId"] as? String ?? "")"
            if key != "|" { guard seen.insert(key).inserted else { continue } }
            let model = message["model"] as? String ?? "unknown"
            guard !model.hasPrefix("<") else { continue }       // "<synthetic>" placeholders
            // Cache re-reads are excluded: they repeat the same context on every request.
            let tokens = ["input_tokens", "output_tokens", "cache_creation_input_tokens"]
                .reduce(0) { $0 + ((u[$1] as? NSNumber)?.intValue ?? 0) }
            out[cal.startOfDay(for: date), default: [:]][model, default: 0] += tokens
        }
        return out
    }

    /// Prompt size of the last request in a transcript (input + cache), read from its tail.
    static func latestContextTokens(transcript path: String) -> Int? {
        guard let line = lastLine(of: path, containing: "\"usage\""),
              let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let u = (obj["message"] as? [String: Any])?["usage"] as? [String: Any] else { return nil }
        let keys = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
        return keys.reduce(0) { $0 + ((u[$1] as? NSNumber)?.intValue ?? 0) }
    }

    // MARK: Codex

    /// Sum of each of today's Codex sessions' latest total (input + output tokens).
    static func codexTokensToday(now: Date) -> Int? {
        let base = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: now)
        let day = base.appendingPathComponent(String(format: "sessions/%04d/%02d/%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0))
        guard let files = try? FileManager.default.contentsOfDirectory(at: day, includingPropertiesForKeys: nil) else {
            return FileManager.default.fileExists(atPath: base.path) ? 0 : nil
        }
        var total = 0
        for file in files where file.lastPathComponent.hasPrefix("rollout-") && file.pathExtension == "jsonl" {
            guard let line = lastLine(of: file.path, containing: "\"total_token_usage\""),
                  let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let info = (obj["payload"] as? [String: Any])?["info"] as? [String: Any],
                  let usage = info["total_token_usage"] as? [String: Any] else { continue }
            total += ["input_tokens", "output_tokens"].reduce(0) { $0 + ((usage[$1] as? NSNumber)?.intValue ?? 0) }
        }
        return total
    }

    static func codexLimits(now: Date) -> (windows: [AgentUsage.Window], asOf: Date)? {
        let base = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
        let sessions = base.appendingPathComponent("sessions")
        guard let newest = newestRollout(in: sessions),
              let line = lastLine(of: newest.path, containing: "\"rate_limits\""),
              let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let payload = obj["payload"] as? [String: Any],
              let limits = payload["rate_limits"] as? [String: Any] else { return nil }
        let asOf = (try? newest.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now
        var windows: [AgentUsage.Window] = []
        for key in ["primary", "secondary"] {
            guard let w = limits[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue else { continue }
            let minutes = (w["window_minutes"] as? NSNumber)?.intValue ?? 0
            let resets = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            // A window that has reset since Codex last wrote it is empty again.
            let current = (resets.map { $0 < now } ?? false) ? 0 : used
            windows.append(.init(label: windowLabel(minutes: minutes), usedPercent: current, resetsAt: resets))
        }
        return (windows, asOf)
    }

    static func windowLabel(minutes: Int) -> String {
        if minutes >= 7 * 24 * 60 - 60 { return "Week" }
        if minutes >= 60 { return "\(minutes / 60) h" }
        return "\(minutes) min"
    }

    /// The most recently written rollout file, looking at the newest day folders only.
    static func newestRollout(in sessions: URL) -> URL? {
        let fm = FileManager.default
        func sortedDirs(_ url: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        var days: [URL] = []
        for year in sortedDirs(sessions).prefix(2) {
            for month in sortedDirs(year).prefix(2) { days.append(contentsOf: sortedDirs(month).prefix(4)) }
            if days.count >= 4 { break }
        }
        let files = days.prefix(4).flatMap { day in
            ((try? fm.contentsOfDirectory(at: day, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("rollout-") && $0.pathExtension == "jsonl" }
        }
        return files.max { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return da < db
        }
    }

    // MARK: Files

    /// The last line of a file that contains `needle`, from its last 512 KB.
    static func lastLine(of path: String, containing needle: String) -> Data? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let window: UInt64 = 512 * 1024
        try? handle.seek(toOffset: size > window ? size - window : 0)
        guard let tail = try? handle.readToEnd() else { return nil }
        let marker = Data(needle.utf8)
        return tail.split(separator: 0x0A).last { $0.range(of: marker) != nil }.map { Data($0) }
    }
}
