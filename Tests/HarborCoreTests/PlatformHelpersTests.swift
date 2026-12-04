import XCTest
@testable import HarborCore

final class PlatformHelpersTests: XCTestCase {
    private func file(_ name: String, added: TimeInterval? = nil, modified: TimeInterval? = nil, size: UInt64 = 0, dir: Bool = false) -> FileEntry {
        FileEntry(path: "/d/" + name, name: name, isDirectory: dir, size: size,
                  dateAdded: added.map { Date(timeIntervalSince1970: $0) }, dateModified: modified.map { Date(timeIntervalSince1970: $0) })
    }

    func testStackSorting() {
        let files = [file("b.pdf", added: 10, modified: 50, size: 5), file("a.png", added: 30, modified: 20, size: 50),
                     file(".DS_Store", added: 99), file("c.zip.download", added: 100), file("Folder", added: 20, dir: true),
                     file("file10.txt", modified: 5, size: 1), file("file2.txt", modified: 6, size: 1)]
        XCTAssertEqual(FileStackSorter.sorted(files, by: .dateAdded).map(\.name), ["a.png", "Folder", "b.pdf", "file2.txt", "file10.txt"])
        XCTAssertEqual(FileStackSorter.sorted(files, by: .dateModified).first?.name, "b.pdf")
        XCTAssertEqual(FileStackSorter.sorted(files, by: .name).map(\.name), ["a.png", "b.pdf", "file2.txt", "file10.txt", "Folder"])
        XCTAssertEqual(FileStackSorter.sorted(files, by: .kind).first?.name, "Folder")
        XCTAssertEqual(FileStackSorter.sorted(files, by: .size).first?.name, "a.png")
        XCTAssertEqual(FileStackSorter.sorted(files, by: .name, limit: 2).count, 2)
    }

    func testPathExpansionAndDisplay() {
        XCTAssertEqual(FileStackSorter.expand(path: "~/Downloads", home: "/Users/me"), "/Users/me/Downloads")
        XCTAssertEqual(FileStackSorter.expand(path: "~", home: "/Users/me"), "/Users/me")
        XCTAssertEqual(FileStackSorter.expand(path: "/tmp", home: "/Users/me"), "/tmp")
        XCTAssertEqual(FileStackSorter.resolvedDisplay(.automatic, itemCount: 3), .fan)
        XCTAssertEqual(FileStackSorter.resolvedDisplay(.automatic, itemCount: 30), .grid)
        XCTAssertEqual(FileStackSorter.resolvedDisplay(.list, itemCount: 3), .list)
    }

    func testDockDefaultsPlans() {
        XCTAssertEqual(SystemDockDefaults.hideCommands()[0], ["write", "com.apple.dock", "autohide", "-bool", "true"])
        let restoreAbsent = SystemDockDefaults.restoreCommands(to: SystemDockSnapshot(autohide: nil, autohideDelay: nil))
        XCTAssertEqual(restoreAbsent.map { $0[0] }, ["delete", "delete", "delete"])
        let restore = SystemDockDefaults.restoreCommands(to: SystemDockSnapshot(autohide: false, autohideDelay: 0.2, autohideTimeModifier: 0.5))
        XCTAssertEqual(restore[0], ["write", "com.apple.dock", "autohide", "-bool", "false"])
        XCTAssertEqual(restore[1], ["write", "com.apple.dock", "autohide-delay", "-float", "0.2"])
        XCTAssertTrue(SystemDockDefaults.looksHiddenByHarbor(autohide: true, delay: 1000))
        XCTAssertFalse(SystemDockDefaults.looksHiddenByHarbor(autohide: true, delay: 0.5))
        XCTAssertEqual(SystemDockDefaults.parseBool("1\n"), true)
        XCTAssertEqual(SystemDockDefaults.parseBool("0"), false)
        XCTAssertNil(SystemDockDefaults.parseBool("The domain/default pair does not exist"))
        XCTAssertEqual(SystemDockDefaults.parseNumber(" 0.5\n"), 0.5)
        let snap = SystemDockSnapshot(autohide: true, autohideDelay: 1)
        XCTAssertEqual(try JSONDecoder().decode(SystemDockSnapshot.self, from: JSONEncoder().encode(snap)), snap)
    }

    func testDockTileBadges() {
        let tiles = [
            DockTileSnapshot(subrole: "AXApplicationDockItem", title: "Mail", url: "file:///System/Applications/Mail.app/", statusLabel: "3"),
            DockTileSnapshot(subrole: "AXApplicationDockItem", title: "Safari", url: "file:///Applications/Safari.app/", statusLabel: nil),
            DockTileSnapshot(subrole: "AXFolderDockItem", title: "Downloads", url: "file:///Users/me/Downloads/", statusLabel: "1"),
            DockTileSnapshot(subrole: "AXApplicationDockItem", title: "Ghost", url: "file:///Applications/Ghost.app/", statusLabel: " "),
            DockTileSnapshot(subrole: nil, title: "Messages", url: "/System/Applications/Messages.app", statusLabel: "12"),
        ]
        let ids = ["/System/Applications/Mail.app": "com.apple.mail", "/Applications/Safari.app": "com.apple.Safari",
                   "/System/Applications/Messages.app": "com.apple.MobileSMS"]
        XCTAssertEqual(DockTileParsing.badges(from: tiles) { ids[$0] }, ["com.apple.mail": "3", "com.apple.MobileSMS": "12"])
        XCTAssertNil(DockTileParsing.filePath(fromURLString: "https://x.com"))
        XCTAssertEqual(DockTileParsing.displayBadge("1234"), "999+")
        XCTAssertEqual(DockTileParsing.displayBadge("12"), "12")
        XCTAssertEqual(DockTileParsing.displayBadge("•"), "•")
    }

    func testWindowFiltering() {
        let raw = [
            RawWindow(windowID: 1, processID: 9, title: "Doc", frame: HarborRect(x: 0, y: 0, width: 800, height: 600)),
            RawWindow(windowID: 2, processID: 9, title: "", frame: HarborRect(x: 0, y: 0, width: 400, height: 300), isMinimized: true),
            RawWindow(windowID: 3, processID: 9, title: "Tooltip", frame: HarborRect(x: 0, y: 0, width: 20, height: 20)),
            RawWindow(windowID: 4, processID: 9, title: "Menu", frame: HarborRect(x: 0, y: 0, width: 300, height: 300), layer: 25),
            RawWindow(windowID: 5, processID: 9, title: "Panel", frame: HarborRect(x: 0, y: 0, width: 300, height: 300), subrole: "AXFloatingWindow"),
            RawWindow(windowID: 6, processID: 9, title: "Clear", frame: HarborRect(x: 0, y: 0, width: 300, height: 300), alpha: 0),
            RawWindow(windowID: 1, processID: 9, title: "Doc dup", frame: HarborRect(x: 0, y: 0, width: 800, height: 600)),
            RawWindow(windowID: 7, processID: 9, title: "Sheet", frame: HarborRect(x: 0, y: 0, width: 300, height: 300), subrole: "AXDialog"),
        ]
        let out = WindowFiltering.userWindows(raw)
        XCTAssertEqual(out.map(\.windowID), [1, 7, 2])
        XCTAssertEqual(out.last?.title, "Untitled")
        XCTAssertTrue(out.last?.isMinimized ?? false)
    }

    func testFittedSize() {
        let s = WindowFiltering.fittedSize(source: (1600, 1000), max: (320, 200))
        XCTAssertEqual(s.width, 320); XCTAssertEqual(s.height, 200)
        let small = WindowFiltering.fittedSize(source: (100, 50), max: (320, 200))
        XCTAssertEqual(small.width, 100)
        XCTAssertEqual(WindowFiltering.fittedSize(source: (0, 10), max: (1, 1)).width, 0)
    }

    func testLRUCache() {
        let clock = ManualClock()
        let cache = ExpiringLRUCache<Int, String>(capacity: 2, lifetime: 10, clock: clock)
        cache.set("a", for: 1); cache.set("b", for: 2)
        XCTAssertEqual(cache.value(for: 1), "a")      // 1 becomes most recent
        cache.set("c", for: 3)                         // evicts 2
        XCTAssertNil(cache.value(for: 2))
        XCTAssertEqual(cache.value(for: 1), "a")
        clock.advance(by: 11)
        XCTAssertNil(cache.value(for: 1))
        XCTAssertEqual(cache.count, 1)
        cache.removeAll()
        XCTAssertEqual(cache.count, 0)
    }

    func testSettingsLinks() {
        for p in SystemPermission.allCases {
            XCTAssertTrue(SystemSettingsLinks.url(for: p).hasPrefix("x-apple.systempreferences:"))
            XCTAssertFalse(SystemSettingsLinks.reason(for: p).isEmpty)
        }
        XCTAssertEqual(SystemSettingsLinks.automationTarget(for: .automationSpotify), "com.spotify.client")
        XCTAssertNil(SystemSettingsLinks.automationTarget(for: .calendar))
    }

    func testFakes() async throws {
        let np = FakeNowPlayingService(FakeNowPlayingService.sample)
        np.send(.togglePlayPause)
        XCTAssertEqual(np.nowPlaying?.isPlaying, false)
        let trash = FakeTrashService()
        try trash.moveToTrash(["/x"])
        XCTAssertTrue(trash.isFull)
        try await trash.emptyTrash()
        XCTAssertFalse(trash.isFull)
        let cal = FakeCalendarService(authorization: .denied)
        do { _ = try await cal.events(from: Date(), to: Date()); XCTFail() } catch {}
        let perms = FakePermissionsService()
        let st = await perms.request(.calendar)
        XCTAssertEqual(st, .granted)
        let stacks = FakeFileStackService()
        var got: [[FileEntry]] = []
        let sub = stacks.subscribe(to: .downloads) { got.append($0) }
        stacks.set([file("a", added: 1)], for: .downloads)
        XCTAssertEqual(got.last?.count, 1)
        sub.cancel()
        let w = FakeWindowService(windows: [1: [WindowInfo(windowID: 5, processID: 1, title: "t", frame: .zero)]])
        w.close(w.windows(forProcessID: 1)[0])
        XCTAssertTrue(w.windows(forProcessID: 1).isEmpty)
    }
}
