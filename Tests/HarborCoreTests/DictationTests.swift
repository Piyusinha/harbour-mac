import XCTest
@testable import HarborCore

final class DictationTests: XCTestCase {
    private typealias Bit = DictationShortcut.Bit
    private typealias Flag = DictationShortcut.Flag

    // MARK: Shortcut

    func testModifierChordMatchesExactlyAndIgnoresUntrackedBits() {
        let s = DictationShortcut.fnShift
        let capsLock: UInt64 = 0x0001_0000
        XCTAssertTrue(s.matchesModifiers(Bit.fn | Bit.leftShift))
        XCTAssertTrue(s.matchesModifiers(Bit.fn | Bit.leftShift | capsLock | Flag.shift))
        XCTAssertFalse(s.matchesModifiers(Bit.fn | Bit.rightShift), "right shift is a different key")
        XCTAssertFalse(s.matchesModifiers(Bit.fn | Bit.leftShift | Bit.leftCommand), "an extra modifier is a different chord")
        XCTAssertFalse(s.matchesModifiers(Bit.fn))
        XCTAssertFalse(s.matchesKey(code: 49, flags: Flag.option))
    }

    func testKeyChordMatchesKeyAndModifiers() {
        let s = DictationShortcut.optionSpace
        XCTAssertTrue(s.usesKey)
        XCTAssertTrue(s.matchesKey(code: 49, flags: Flag.option | Bit.leftOption))
        XCTAssertFalse(s.matchesKey(code: 49, flags: Flag.option | Flag.command))
        XCTAssertFalse(s.matchesKey(code: 50, flags: Flag.option))
        XCTAssertFalse(s.matchesModifiers(Bit.leftOption))
    }

    func testPresetsByNameFallBackToDefault() {
        XCTAssertEqual(DictationShortcut.named("Right ⌥"), .rightOption)
        XCTAssertEqual(DictationShortcut.named("nonsense"), .default)
        XCTAssertEqual(DictationShortcut.named(nil), .fnShift)
        XCTAssertEqual(Set(DictationShortcut.presets.map(\.name)).count, DictationShortcut.presets.count)
        XCTAssertTrue(DictationShortcut.rightOption.isLoneModifier)
        XCTAssertFalse(DictationShortcut.fnShift.isLoneModifier)
        XCTAssertFalse(DictationShortcut.optionSpace.isLoneModifier)
    }

    func testLatchFiresOncePerPress() {
        var latch = DictationChordLatch()
        let s = DictationShortcut.fnShift
        XCTAssertFalse(latch.flagsChanged(Bit.fn, shortcut: s))
        XCTAssertTrue(latch.flagsChanged(Bit.fn | Bit.leftShift, shortcut: s))
        XCTAssertFalse(latch.flagsChanged(Bit.fn | Bit.leftShift, shortcut: s), "held: no repeat")
        XCTAssertFalse(latch.flagsChanged(Bit.fn, shortcut: s))
        XCTAssertFalse(latch.flagsChanged(0, shortcut: s))
        XCTAssertTrue(latch.flagsChanged(Bit.fn | Bit.leftShift, shortcut: s), "a fresh press fires again")
    }

    // MARK: Transient widgets in the dock

    private func layout(_ mode: RowMode) -> DockLayout {
        DockLayout(rowMode: mode,
                   apps: [.app("com.apple.finder", "Finder"), .divider, .trash],
                   widgets: [BuiltinWidget.analogClock.makeItem()])
    }

    private var dictationTile: DockItem {
        DockItem(id: UUID.deterministic(from: "transient-widget:harbor.dictation"),
                 content: .widget(WidgetInstance(extensionID: "harbor.dictation", kind: "recording", size: .large)), isPinned: false)
    }

    func testTransientWidgetLeadsTheWidgetRow() {
        let rows = DockLayoutEngine().rows(for: layout(.two), running: [], transientWidgets: [dictationTile])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[1].first?.id, dictationTile.id)
        XCTAssertTrue(rows[1][0].isTransient)
        XCTAssertFalse(rows[1][1].isTransient)
    }

    func testTransientWidgetInOneRowDockGetsADivider() {
        var l = layout(.one); l.widgets = []
        let rows = DockLayoutEngine().rows(for: l, running: [], transientWidgets: [dictationTile])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].first?.id, dictationTile.id)
        XCTAssertTrue(rows[0][1].item.content.isDivider)
    }

    func testTransientWidgetShowsEvenWithWidgetsHidden() {
        let rows = DockLayoutEngine().rows(for: layout(.two), running: [], showWidgets: false, transientWidgets: [dictationTile])
        XCTAssertEqual(rows.last?.map(\.id), [dictationTile.id])
    }

    func testNonWidgetTransientsAreIgnored() {
        let rows = DockLayoutEngine().rows(for: layout(.two), running: [], transientWidgets: [DockItem(content: .divider)])
        XCTAssertEqual(rows[1].count, 1)
    }

    func testMicrophonePermissionRoundTrips() throws {
        let data = try JSONEncoder().encode([ExtensionPermission.microphone])
        XCTAssertEqual(String(data: data, encoding: .utf8), "[\"microphone\"]")
        XCTAssertEqual(try JSONDecoder().decode([ExtensionPermission].self, from: data), [.microphone])
        XCTAssertEqual(ExtensionPermission.microphone.risk, .high)
    }
}
