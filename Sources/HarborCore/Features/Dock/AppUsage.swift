import Foundation

/// How often each app is used, as an exponentially decaying score.
///
/// Every activation adds 1; the score halves every `halfLife`. Scores are
/// stored with the time they were last brought up to date, so ranking several
/// apps at the same `now` decays them all by the same factor and their order
/// never changes just because time passed.
public struct AppUsageStats: Codable, Hashable, Sendable {
    public struct Record: Codable, Hashable, Sendable {
        public var score: Double
        public var lastUsed: Date
        public init(score: Double, lastUsed: Date) { self.score = score; self.lastUsed = lastUsed }
    }

    public var records: [String: Record]

    /// Three days: a week-old habit still counts, last month's barely does.
    public static let halfLife: TimeInterval = 3 * 86_400
    /// Records kept (lowest scores are dropped first).
    public static let capacity = 300

    public init(records: [String: Record] = [:]) { self.records = records }

    /// The key an app is tracked under (same as `AppReference.key` without the name fallback).
    public static func key(bundleIdentifier: String?, path: String?) -> String? {
        if let b = bundleIdentifier, !b.isEmpty { return b.lowercased() }
        if let p = path, !p.isEmpty { return (p as NSString).standardizingPath }
        return nil
    }

    public static func key(for ref: AppReference) -> String? { key(bundleIdentifier: ref.bundleIdentifier, path: ref.path) }
    public static func key(for app: RunningAppInfo) -> String? { key(bundleIdentifier: app.bundleIdentifier, path: app.path) }

    static func decayed(_ score: Double, from then: Date, to now: Date) -> Double {
        let dt = max(0, now.timeIntervalSince(then))
        return score * pow(0.5, dt / halfLife)
    }

    /// Records one activation (the app came to the front).
    public mutating func recordActivation(of key: String, at now: Date = Date()) {
        let current = records[key].map { Self.decayed($0.score, from: $0.lastUsed, to: now) } ?? 0
        records[key] = Record(score: current + 1, lastUsed: now)
        if records.count > Self.capacity { prune(at: now) }
    }

    /// The decayed score at `now` (0 for apps never seen).
    public func score(for key: String?, at now: Date = Date()) -> Double {
        guard let key, let r = records[key] else { return 0 }
        return Self.decayed(r.score, from: r.lastUsed, to: now)
    }

    public func lastUsed(_ key: String?) -> Date? { key.flatMap { records[$0]?.lastUsed } }

    private mutating func prune(at now: Date) {
        let keep = records.sorted { score(for: $0.key, at: now) > score(for: $1.key, at: now) }.prefix(Self.capacity)
        records = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }
}

/// Running apps that didn't fit in the dock, shown as one stack tile.
/// Live state: produced by `DockLayoutEngine`, never stored.
public struct AppOverflow: Codable, Hashable, Sendable {
    /// Most recently used first (the top of the pile).
    public var apps: [AppReference]
    public init(apps: [AppReference]) { self.apps = apps }
}

// MARK: - Suggestions

/// What macOS remembers about an installed app's use (Spotlight's
/// `kMDItemUsedDates` / `kMDItemLastUsedDate` / `kMDItemUseCount`).
public struct AppHistoryRecord: Hashable, Sendable {
    public var app: AppReference
    /// Days the app was used (one date per day, as Spotlight records them).
    public var usedDays: [Date]
    public var lastUsed: Date?
    public init(app: AppReference, usedDays: [Date], lastUsed: Date? = nil) {
        self.app = app; self.usedDays = usedDays; self.lastUsed = lastUsed
    }
}

/// Installed apps' use history. macOS: `SpotlightAppHistoryService`.
public protocol AppHistoryProviding: AnyObject {
    var records: [AppHistoryRecord] { get }
    func subscribe(_ handler: @escaping ([AppHistoryRecord]) -> Void) -> HarborSubscription
}

/// An app the dock suggests, with how strongly.
public struct AppSuggestion: Hashable, Sendable {
    public var app: AppReference
    /// Selection score: long-term habit plus what Harbor saw recently.
    public var score: Double
    /// Long-term habit only; orders the suggestions so they don't reshuffle while you work.
    public var habit: Double
    public init(app: AppReference, score: Double, habit: Double) { self.app = app; self.score = score; self.habit = habit }
}

public enum AppSuggestionRanker {
    /// A day of use counts half after three weeks; days older than 90 are ignored.
    public static let habitHalfLifeDays = 21.0
    public static let habitWindowDays = 90.0
    /// How much Harbor's own activation count (half-life 3 days) adds, capped.
    public static let recentWeight = 0.35
    public static let recentCap = 12.0

    public static func habit(_ record: AppHistoryRecord, now: Date) -> Double {
        var days = record.usedDays
        if days.isEmpty, let last = record.lastUsed { days = [last] }
        return days.reduce(0) { sum, day in
            let age = now.timeIntervalSince(day) / 86_400
            guard age <= habitWindowDays else { return sum }
            return sum + pow(0.5, max(0, age) / habitHalfLifeDays)
        }
    }

    /// Ranks every app Harbor knows about, best first. Apps with no use at all are left out.
    public static func rank(history: [AppHistoryRecord], usage: AppUsageStats, hidden: Set<String>, now: Date = Date()) -> [AppSuggestion] {
        var byKey: [String: AppSuggestion] = [:]
        for record in history {
            guard let key = AppUsageStats.key(for: record.app), !hidden.contains(key) else { continue }
            let h = habit(record, now: now)
            let s = h + recentWeight * min(recentCap, usage.score(for: key, at: now))
            if s > 0 { byKey[key] = AppSuggestion(app: record.app, score: s, habit: h) }
        }
        // Apps Harbor saw but Spotlight doesn't know (e.g. outside /Applications).
        for (key, _) in usage.records where byKey[key] == nil && !hidden.contains(key) {
            let s = recentWeight * min(recentCap, usage.score(for: key, at: now))
            guard s > 0, key.contains(".") || key.hasPrefix("/") else { continue }
            let ref = key.hasPrefix("/") ? AppReference(path: key, displayName: ((key as NSString).lastPathComponent as NSString).deletingPathExtension)
                                          : AppReference(bundleIdentifier: key, displayName: key)
            byKey[key] = AppSuggestion(app: ref, score: s, habit: 0)
        }
        return byKey.values.sorted { a, b in
            if abs(a.score - b.score) > 1e-9 { return a.score > b.score }
            return a.app.displayName.localizedCaseInsensitiveCompare(b.app.displayName) == .orderedAscending
        }
    }
}
