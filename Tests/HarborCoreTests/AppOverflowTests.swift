import XCTest
@testable import HarborCore

final class AppOverflowTests: XCTestCase {
    private let engine = DockLayoutEngine()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func app(_ pid: Int32, _ bundle: String, active: Bool = false, launched: TimeInterval = 0) -> RunningAppInfo {
        RunningAppInfo(processID: pid, bundleIdentifier: bundle, name: bundle, isActive: active,
                       launchDate: Date(timeIntervalSince1970: launched))
    }

    private func layout(max: Int) -> DockLayout {
        DockLayout(rowMode: .one, apps: [.app("com.pinned", "Pinned"), .divider, .trash], maxRunningApps: max)
    }

    private func names(_ row: [DockEntry]) -> [String] {
        row.map { e in
            switch e.item.content {
            case .app(let a): return a.bundleIdentifier ?? a.displayName
            case .appOverflow(let o): return "stack[" + o.apps.compactMap(\.bundleIdentifier).joined(separator: ",") + "]"
            case .divider: return "|"
            case .trash: return "trash"
            default: return "?"
            }
        }
    }

    func testFinderLeadsAndTrashEnds() {
        let row = engine.rows(for: DockLayout(apps: [.app("com.a", "A")]), running: [])[0]
        XCTAssertEqual(names(row), ["com.apple.finder", "com.a", "trash"])
        XCTAssertTrue(row[0].isTransient)
    }

    func testPinnedFinderIsNotDuplicated() {
        let row = engine.rows(for: DockLayout(apps: [.app("com.a", "A"), .app("com.apple.finder", "Finder"), .trash]),
                              running: [app(1, "com.apple.finder")])[0]
        XCTAssertEqual(names(row), ["com.a", "com.apple.finder", "trash"])
    }

    func testRunningFinderIsNotAlsoTransient() {
        let row = engine.rows(for: layout(max: 5), running: [app(1, "com.apple.finder"), app(2, "com.x")])[0]
        XCTAssertEqual(names(row), ["com.apple.finder", "com.pinned", "com.x", "|", "trash"])
    }

    func testUnderLimitShowsAllInLaunchOrder() {
        let running = [app(2, "com.b", launched: 20), app(1, "com.a", launched: 10)]
        let row = engine.rows(for: layout(max: 5), running: running)[0]
        XCTAssertEqual(names(row), ["com.apple.finder", "com.pinned", "com.a", "com.b", "|", "trash"])
        XCTAssertFalse(row.contains { $0.item.content.isAppOverflow })
    }

    func testOverLimitKeepsMostUsedAndStacksTheRest() {
        var usage = AppUsageStats()
        for _ in 0..<5 { usage.recordActivation(of: "com.c", at: now) }
        for _ in 0..<3 { usage.recordActivation(of: "com.a", at: now) }
        usage.recordActivation(of: "com.d", at: now.addingTimeInterval(-60))
        usage.recordActivation(of: "com.b", at: now)
        let running = [app(1, "com.a", launched: 1), app(2, "com.b", launched: 2), app(3, "com.c", launched: 3), app(4, "com.d", launched: 4)]
        let row = engine.rows(for: layout(max: 2), running: running, usage: usage, now: now)[0]
        // c and a are used most: they get icons, in launch order. b (used just now) tops the stack, then d.
        XCTAssertEqual(names(row), ["com.apple.finder", "com.pinned", "com.a", "com.c", "stack[com.b,com.d]", "|", "trash"])
    }

    func testFrontmostAppAlwaysGetsAnIcon() {
        var usage = AppUsageStats()
        for _ in 0..<9 { usage.recordActivation(of: "com.a", at: now) }
        let running = [app(1, "com.a", launched: 1), app(2, "com.b", active: true, launched: 2)]
        let row = engine.rows(for: layout(max: 1), running: running, usage: usage, now: now)[0]
        XCTAssertEqual(names(row), ["com.apple.finder", "com.pinned", "com.b", "stack[com.a]", "|", "trash"])
    }

    func testRunningLimitFromScreenSpaceWins() {
        let running = [app(1, "com.a", launched: 1), app(2, "com.b", launched: 2), app(3, "com.c", launched: 3)]
        let row = engine.rows(for: layout(max: 5), running: running, now: now, runningLimit: 0)[0]
        XCTAssertEqual(names(row), ["com.apple.finder", "com.pinned", "stack[com.c,com.b,com.a]", "|", "trash"])
    }

    func testOverflowHasStableIDAndCountsBadges() {
        let running = [app(1, "com.a", launched: 1), app(2, "com.b", launched: 2)]
        let row = engine.rows(for: layout(max: 0), running: running, badges: ["com.a": "3"], now: now)[0]
        let stack = row.first { $0.item.content.isAppOverflow }
        XCTAssertEqual(stack?.id, DockLayoutEngine.overflowEntryID)
        XCTAssertEqual(stack?.decoration.badge, "1")
        XCTAssertFalse(DockItemContent.appOverflow(AppOverflow(apps: [])).isRemovable)
    }

    func testEditorNeverStoresOverflow() throws {
        var editor = DockEditor(layout: DockLayout(apps: [.app("a", "A"), DockItem(content: .appOverflow(AppOverflow(apps: []))), .trash]))
        XCTAssertFalse(editor.layout.apps.contains { $0.content.isAppOverflow })
        XCTAssertThrowsError(try editor.insert(DockItem(content: .appOverflow(AppOverflow(apps: [])))))
    }

    func testUsageDecaysWithHalfLife() {
        var usage = AppUsageStats()
        usage.recordActivation(of: "k", at: now)
        XCTAssertEqual(usage.score(for: "k", at: now), 1, accuracy: 1e-9)
        XCTAssertEqual(usage.score(for: "k", at: now.addingTimeInterval(AppUsageStats.halfLife)), 0.5, accuracy: 1e-9)
        usage.recordActivation(of: "k", at: now.addingTimeInterval(AppUsageStats.halfLife))
        XCTAssertEqual(usage.score(for: "k", at: now.addingTimeInterval(AppUsageStats.halfLife)), 1.5, accuracy: 1e-9)
        XCTAssertEqual(usage.score(for: "missing", at: now), 0)
    }

    func testMaxRunningAppsDecodesTolerantly() throws {
        let decoded = try JSONDecoder().decode(DockLayout.self, from: Data(#"{"apps":[],"widgets":[]}"#.utf8))
        XCTAssertEqual(decoded.maxRunningApps, DockLayout.defaultMaxRunningApps)
        let negative = try JSONDecoder().decode(DockLayout.self, from: Data(#"{"maxRunningApps":-3}"#.utf8))
        XCTAssertEqual(negative.maxRunningApps, 0)
    }
}

final class SmartDockTests: XCTestCase {
    private let engine = DockLayoutEngine()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func days(_ n: Int, from: Date) -> [Date] { (0..<n).map { from.addingTimeInterval(-Double($0) * 86_400) } }
    private func rec(_ id: String, _ n: Int) -> AppHistoryRecord {
        AppHistoryRecord(app: AppReference(bundleIdentifier: id, displayName: id), usedDays: days(n, from: now))
    }
    private func names(_ row: [DockEntry]) -> [String] {
        row.map { e in
            switch e.item.content {
            case .app(let a): return a.bundleIdentifier ?? a.displayName
            case .appOverflow(let o): return "stack[" + o.apps.compactMap(\.bundleIdentifier).joined(separator: ",") + "]"
            case .divider: return "|"; case .trash: return "trash"; case .stack: return "downloads"
            default: return "?"
            }
        }
    }

    func testRankerPrefersHabitsAndSkipsUnused() {
        let ranked = AppSuggestionRanker.rank(history: [rec("com.chrome", 30), rec("com.slack", 10), rec("com.contacts", 0)],
                                              usage: AppUsageStats(), hidden: [], now: now)
        XCTAssertEqual(ranked.map(\.app.bundleIdentifier), ["com.chrome", "com.slack"])
    }

    func testRankerIgnoresOldUseAndHidden() {
        let old = AppHistoryRecord(app: AppReference(bundleIdentifier: "com.old", displayName: "Old"),
                                   usedDays: days(20, from: now.addingTimeInterval(-200 * 86_400)))
        let ranked = AppSuggestionRanker.rank(history: [old, rec("com.a", 3), rec("com.b", 2)], usage: AppUsageStats(),
                                              hidden: ["com.b"], now: now)
        XCTAssertEqual(ranked.map(\.app.bundleIdentifier), ["com.a"])
    }

    func testSmartDockShowsEssentialsKeptSuggestedThenTail() {
        var layout = DockLayout(rowMode: .one, apps: [.app("com.contacts", "Contacts"), .app("com.kept", "Kept"), .divider,
                                                       DockItem(content: .stack(.downloads)), .trash],
                                smartApps: true, suggestedAppCount: 2,
                                keptApps: [AppReference(bundleIdentifier: "com.kept", displayName: "Kept")])
        layout.maxRunningApps = 1
        let suggestions = AppSuggestionRanker.rank(history: [rec("com.chrome", 30), rec("com.slack", 10), rec("com.notes", 2)],
                                                   usage: AppUsageStats(), hidden: [], now: now)
        let running = [RunningAppInfo(processID: 1, bundleIdentifier: "com.x", name: "X", launchDate: now),
                       RunningAppInfo(processID: 2, bundleIdentifier: "com.y", name: "Y", isActive: true, launchDate: now),
                       RunningAppInfo(processID: 3, bundleIdentifier: "com.chrome", name: "Chrome", launchDate: now)]
        let row = engine.rows(for: layout, running: running, now: now, suggestions: suggestions,
                              essentials: [AppReference(bundleIdentifier: "com.apple.apps.launcher", displayName: "Apps")])[0]
        // Contacts (pinned but unused, not kept) is gone; Chrome is suggested, not an extra running app;
        // Y is frontmost so it gets the one running slot; X goes into the stack.
        XCTAssertEqual(names(row), ["com.apple.finder", "com.apple.apps.launcher", "com.kept", "com.chrome", "com.slack",
                                    "com.y", "stack[com.x]", "|", "downloads", "trash"])
        XCTAssertTrue(row[3].isSuggested)
        XCTAssertTrue(row[3].decoration.isRunning)
        XCTAssertFalse(row[2].isTransient, "kept apps can be removed")
        XCTAssertEqual(row[2].id, DockLayoutEngine.keptEntryID(for: AppReference(bundleIdentifier: "com.kept", displayName: "Kept")))
    }

    func testHiddenSuggestionIsSkippedButRunningStillShows() {
        let layout = DockLayout(apps: [.trash], smartApps: true, suggestedAppCount: 5, hiddenSuggestionKeys: ["com.chrome"])
        let suggestions = AppSuggestionRanker.rank(history: [rec("com.chrome", 30)], usage: AppUsageStats(), hidden: [], now: now)
        let running = [RunningAppInfo(processID: 3, bundleIdentifier: "com.chrome", name: "Chrome", launchDate: now)]
        let row = engine.rows(for: layout, running: running, now: now, suggestions: suggestions)[0]
        XCTAssertEqual(names(row), ["com.apple.finder", "com.chrome", "trash"])
        XCTAssertFalse(row[1].isSuggested)
    }

    func testOldSavedLayoutsTurnSmartDockOn() throws {
        let decoded = try JSONDecoder().decode(DockLayout.self, from: Data(#"{"apps":[]}"#.utf8))
        XCTAssertTrue(decoded.smartApps)
        XCTAssertEqual(decoded.suggestedAppCount, DockLayout.defaultSuggestedAppCount)
        XCTAssertFalse(DockLayout().smartApps)
    }

    func testEveryPresetShowsTheSameApps() {
        let rules = DockAppRules(suggestedAppCount: 3, keptApps: [AppReference(bundleIdentifier: "com.kept", displayName: "Kept")],
                                 hiddenSuggestionKeys: ["com.slack"])
        let suggestions = AppSuggestionRanker.rank(history: [rec("com.chrome", 30), rec("com.slack", 10), rec("com.notes", 2)],
                                                   usage: AppUsageStats(), hidden: [], now: now)
        let running = [RunningAppInfo(processID: 1, bundleIdentifier: "com.x", name: "X", launchDate: now)]
        let appRows = PresetCatalog.all.map { preset -> [String] in
            let layout = preset.makeLayout(rowMode: .two).applying(rules)
            let rows = engine.rows(for: layout, running: running, now: now, suggestions: suggestions)
            return names(rows.joined().filter { $0.shelf == .apps })
        }
        XCTAssertGreaterThan(PresetCatalog.all.count, 1)
        for row in appRows { XCTAssertEqual(row, appRows[0]) }
        XCTAssertEqual(appRows[0], ["com.apple.finder", "com.kept", "com.chrome", "com.notes", "com.x", "|", "downloads", "trash"])
    }

    func testRulesMigrateFromOldPerSpaceSettings() throws {
        // A settings file from before the rules were shared: kept apps as keys on the active Space.
        let space = DockSpace(name: "S", layout: DockLayout(apps: [.app("com.a", "A"), .trash]))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(HarborSettings(spaces: [space]))) as! [String: Any]
        json.removeValue(forKey: "appRules")
        var spaces = json["spaces"] as! [[String: Any]]
        var layout = spaces[0]["layout"] as! [String: Any]
        layout.removeValue(forKey: "keptApps")
        layout.removeValue(forKey: "smartApps")
        layout["keptAppKeys"] = ["com.a"]
        layout["maxRunningApps"] = 3
        spaces[0]["layout"] = layout
        json["spaces"] = spaces
        let decoded = try JSONDecoder().decode(HarborSettings.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(decoded.appRules.smartApps)
        XCTAssertEqual(decoded.appRules.maxRunningApps, 3)
        XCTAssertEqual(decoded.appRules.keptApps.map(\.bundleIdentifier), ["com.a"])
    }
}

final class TimeWeatherWidgetTests: XCTestCase {
    func testIsIconSizedOnly() {
        let w = BuiltinWidget.timeWeather
        XCTAssertEqual(w.supportedSizes, [.small], "one icon-sized tile, never wider")
        XCTAssertEqual(w.defaultSize, .small)
        XCTAssertEqual(w.kind, "time.weather")
        // Small in a one-row dock is exactly an app icon square.
        let m = DockGeometry.Metrics(appearance: DockAppearance(), iconSize: 52, rowMode: .one).widgetMetrics(w.defaultSize)
        XCTAssertEqual(m.width, 52)
        XCTAssertEqual(m.height, 52)
    }
}

final class MusicControllerParsingTests: XCTestCase {
    func testBrowserTabWithoutShuffle() {
        // Shape of `media-control get` for a Chrome tab (YouTube Music in the browser).
        let payload: [String: JSONValue] = [
            "title": .string("Sanson Ki Mala"), "artist": .string("Rahat Fateh Ali Khan"),
            "bundleIdentifier": .string("com.google.Chrome"), "playing": .bool(false), "duration": .number(285.6),
            "supportedCommands": .array([0, 1, 2, 3, 4, 5, 24].map { .object(["id": .number(Double($0)), "enabled": .bool(true)]) }),
        ]
        let info = NowPlayingInfo.from(mediaControlPayload: payload)
        XCTAssertEqual(info?.title, "Sanson Ki Mala")
        XCTAssertEqual(info?.supports(.nextTrack), true)
        XCTAssertEqual(info?.supports(.toggleShuffle), false, "browser tabs can't shuffle")
        XCTAssertNil(info?.isShuffling)
    }

    func testPlayerWithShuffleOn() {
        let payload: [String: JSONValue] = [
            "title": .string("Wait For U"), "bundleIdentifier": .string("com.spotify.client"), "playing": .bool(true),
            "shuffleMode": .number(3),
            "supportedCommands": .array([2, 4, 5, 26].map { .object(["id": .number(Double($0)), "enabled": .bool(true)]) }),
        ]
        let info = NowPlayingInfo.from(mediaControlPayload: payload)
        XCTAssertEqual(info?.isShuffling, true)
        XCTAssertEqual(info?.supports(.toggleShuffle), true)
    }

    func testUnknownCommandsMeansEverythingAllowed() {
        let info = NowPlayingInfo(title: "x")
        XCTAssertTrue(info.supports(.toggleShuffle))
    }

    func testAppleScriptShuffleField() {
        let sep = String(AppleScriptNowPlayingParser.separator)
        let out = ["playing", "Song", "Artist", "Album", "200000", "12.5", "https://art", "true"].joined(separator: sep)
        let info = AppleScriptNowPlayingParser.parse(out, source: .spotify, bundleIdentifier: "com.spotify.client")
        XCTAssertEqual(info?.isShuffling, true)
        XCTAssertEqual(info?.duration, 200)
    }

    func testFakeTogglesShuffle() {
        let fake = FakeNowPlayingService(NowPlayingInfo(title: "x"))
        fake.send(.toggleShuffle)
        XCTAssertEqual(fake.nowPlaying?.isShuffling, true)
    }
}
