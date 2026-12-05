import AppKit
import CoreServices
import HarborCore

/// Reads how installed apps have been used from Spotlight metadata
/// (`kMDItemUsedDates`, one date per day of use, and `kMDItemLastUsedDate`),
/// which macOS keeps for every app bundle. Rescans every 30 minutes.
public final class SpotlightAppHistoryService: AppHistoryProviding {
    private let broadcaster = Broadcaster<[AppHistoryRecord]>(initial: [])
    private let queue = DispatchQueue(label: "app.harbor.app-history", qos: .utility)
    private var timer: Timer?

    public static let searchDirectories: [String] = [
        "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
        (NSHomeDirectory() as NSString).appendingPathComponent("Applications"),
    ]

    public init() {
        refresh()
        let timer = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    deinit { timer?.invalidate() }

    public var records: [AppHistoryRecord] { broadcaster.latest ?? [] }

    public func subscribe(_ handler: @escaping ([AppHistoryRecord]) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }

    public func refresh() {
        queue.async { [broadcaster] in
            broadcaster.publishIfChanged(Self.scan())
        }
    }

    static func scan() -> [AppHistoryRecord] {
        let fm = FileManager.default
        var byKey: [String: AppHistoryRecord] = [:]
        var order: [String] = []
        for dir in searchDirectories {
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for name in names where name.hasSuffix(".app") {
                let path = (dir as NSString).appendingPathComponent(name)
                guard let record = record(at: path) else { continue }
                let key = AppUsageStats.key(for: record.app) ?? path
                guard let existing = byKey[key] else { byKey[key] = record; order.append(key); continue }
                // Two copies with one bundle id (Android Studio and Android Studio
                // Preview): suggest the regular release, with both copies' use.
                var keep = isPrerelease(existing.app.displayName) && !isPrerelease(record.app.displayName) ? record : existing
                keep.usedDays = Array(Set(existing.usedDays + record.usedDays)).sorted()
                keep.lastUsed = [existing.lastUsed, record.lastUsed].compactMap { $0 }.max()
                byKey[key] = keep
            }
        }
        return order.compactMap { byKey[$0] }
    }

    static func isPrerelease(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["preview", "beta", "canary", "nightly", "insiders", "dev", "alpha", "eap"].contains { n.contains($0) }
    }

    /// Menu bar extras and background agents (`LSUIElement` / `LSBackgroundOnly`)
    /// never appear in a dock, so they are never suggested.
    static func isDockApp(_ bundle: Bundle?) -> Bool {
        guard let info = bundle?.infoDictionary else { return true }
        func flag(_ key: String) -> Bool {
            if let b = info[key] as? Bool { return b }
            if let s = info[key] as? String { return s == "1" || s.lowercased() == "true" || s.uppercased() == "YES" }
            if let n = info[key] as? NSNumber { return n.boolValue }
            return false
        }
        return !flag("LSUIElement") && !flag("LSBackgroundOnly")
    }

    static func record(at path: String) -> AppHistoryRecord? {
        guard let item = MDItemCreate(kCFAllocatorDefault, path as CFString) else { return nil }
        let days = MDItemCopyAttribute(item, "kMDItemUsedDates" as CFString) as? [Date] ?? []
        let last = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        guard !days.isEmpty || last != nil else { return nil }
        let bundle = Bundle(path: path)
        guard isDockApp(bundle) else { return nil }
        let name = (FileManager.default.displayName(atPath: path) as NSString).deletingPathExtension
        let ref = AppReference(bundleIdentifier: bundle?.bundleIdentifier, path: path, displayName: name)
        return AppHistoryRecord(app: ref, usedDays: Array(Set(days)).sorted(), lastUsed: last)
    }
}
