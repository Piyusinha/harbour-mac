import XCTest
@testable import HarborCore

final class ContrastMathTests: XCTestCase {
    func testRatioMatchesWCAGReferenceValues() {
        XCTAssertEqual(ContrastMath.ratio(.white, .black), 21, accuracy: 0.01)
        XCTAssertEqual(ContrastMath.ratio(.white, .white), 1, accuracy: 0.0001)
        // #777777 on white is the classic 4.48:1 near-miss.
        XCTAssertEqual(ContrastMath.ratio(RGBAColor(hex: "#777777")!, .white), 4.48, accuracy: 0.01)
        XCTAssertEqual(ContrastMath.ratio(.black, .white), ContrastMath.ratio(.white, .black))
    }

    func testCompositeAndFlatten() {
        let half = ContrastMath.composite(RGBAColor.black.withAlpha(0.5), over: .white)
        XCTAssertEqual(half.red, 0.5, accuracy: 0.0001)
        XCTAssertEqual(half.alpha, 1)
        let flat = ContrastMath.flatten([RGBAColor.white.withAlpha(0.5), RGBAColor.black.withAlpha(0.5)], over: .black)
        XCTAssertEqual(flat.red, 0.25, accuracy: 0.0001)
    }

    func testWorstCaseFindsTheBrightBackdropForWhiteText() {
        // White text on clear glass fails over a white wallpaper.
        let worst = ContrastMath.worstCaseRatio(text: .white, layers: [RGBAColor.white.withAlpha(0.16)])
        XCTAssertEqual(worst, 1, accuracy: 0.001)
        // An opaque dark layer makes the backdrop irrelevant.
        XCTAssertGreaterThan(ContrastMath.worstCaseRatio(text: .white, layers: [.black]), 20)
    }

    func testWorstCaseFindsAMidGreyBackdropForGreyText() {
        let grey = RGBAColor(red: 0.5, green: 0.5, blue: 0.5)
        let worst = ContrastMath.worstCaseRatio(text: grey, layers: [RGBAColor.white.withAlpha(0.1)])
        XCTAssertLessThan(worst, 1.2, "some grey backdrop matches the text")
    }

    func testMinimumScrimIsTightAndSufficient() throws {
        let layers = [RGBAColor.white.withAlpha(0.16)]
        let s = try XCTUnwrap(ContrastMath.minimumScrim(texts: [.white], layers: layers))
        // Under a highlight the scrim has to be darker than on top of it.
        let below = try XCTUnwrap(ContrastMath.minimumScrim(texts: [.white], layers: layers, scrimBelow: true))
        XCTAssertGreaterThan(below, s)
        XCTAssertGreaterThan(s, 0)
        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: .white, layers: layers + [RGBAColor.black.withAlpha(s)]), 4.5)
        XCTAssertLessThan(ContrastMath.worstCaseRatio(text: .white, layers: layers + [RGBAColor.black.withAlpha(s - 0.02)]), 4.5)
        XCTAssertEqual(ContrastMath.minimumScrim(texts: [.white], layers: [.black]), 0)
        // Black text can't be rescued by a black scrim.
        XCTAssertNil(ContrastMath.minimumScrim(texts: [.black], layers: []))
    }

    func testLegibleFillKeepsPassingColoursAndDarkensFailingOnes() {
        let dark = RGBAColor(hex: "#1E1E22")!
        XCTAssertEqual(ContrastMath.legibleFill(dark), dark)
        for c in [RGBAColor.systemOrange, .systemGreen, .systemBlue, .systemRed, .systemYellow, .systemTeal] {
            let fixed = ContrastMath.legibleFill(c)
            XCTAssertGreaterThanOrEqual(ContrastMath.ratio(.white, fixed), 4.5, c.hexString)
            XCTAssertLessThan(ContrastMath.darkening(of: c), 0.75, "keeps some of the hue: \(c.hexString)")
        }
    }
}

/// Every text colour Harbor draws on glass, checked against the worst backdrop.
final class GlassTextContrastTests: XCTestCase {
    private let ink = RGBAColor(red: 28 / 255, green: 28 / 255, blue: 30 / 255)

    func testTooltipsPassOverAnyWallpaper() {
        // MaterialPalette: light tooltip = white 82 % with #1C1C1E text; dark = #28282C 86 % with white.
        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: ink, layers: [RGBAColor.white.withAlpha(0.82)]), 4.5)
        let darkTip = RGBAColor(red: 40 / 255, green: 40 / 255, blue: 44 / 255, alpha: 0.86)
        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: .white, layers: [darkTip]), 4.5)
    }

    func testPopoverPrimaryTextPassesOverAnyWallpaper() {
        let light = RGBAColor(red: 250 / 255, green: 250 / 255, blue: 252 / 255, alpha: 0.72)
        let dark = RGBAColor(red: 30 / 255, green: 30 / 255, blue: 34 / 255, alpha: 0.78)
        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: ink, layers: [light]), 4.5)
        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: .white, layers: [dark]), 4.5)
    }

    func testPopoverSecondaryTextPassesWithIncreaseContrast() {
        // MaterialPalette.withIncreasedContrast(): 95 % fills, #48484A / white 80 % secondary text.
        let light = RGBAColor(red: 250 / 255, green: 250 / 255, blue: 252 / 255, alpha: 0.95)
        let dark = RGBAColor(red: 30 / 255, green: 30 / 255, blue: 34 / 255, alpha: 0.95)
        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: RGBAColor(hex: "#48484A")!, layers: [light]), 4.5)
        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: RGBAColor.white.withAlpha(0.8), layers: [dark]), 4.5)
    }

    func testStatusPillAndFanLabelPassOverAnyWallpaper() {
        // DesignTokens.Colors.statusPill / fanLabel: #1E1E22 at 70 % / 72 % with white text.
        let pill = RGBAColor(red: 30 / 255, green: 30 / 255, blue: 34 / 255, alpha: 0.7)
        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: .white, layers: [pill]), 4.5)
    }

    func testBadgeRedPassesWithWhiteText() {
        // DesignTokens.Colors.badge (#E0241A, a touch deeper than #FF3B30, which is 3.6:1).
        XCTAssertGreaterThanOrEqual(ContrastMath.ratio(.white, RGBAColor(hex: "#E0241A")!), 4.5)
        XCTAssertLessThan(ContrastMath.ratio(.white, RGBAColor(hex: "#FF3B30")!), 4.5)
    }

    func testStatusPillTonesAreDarkenedForWhiteText() {
        for tone in [RGBAColor.systemBlue, .systemGreen, .systemOrange, .systemRed] {
            XCTAssertGreaterThanOrEqual(ContrastMath.ratio(.white, ContrastMath.legibleFill(tone)), 4.5)
        }
    }

    func testGlassWidgetScrimMakesWhiteTextLegible() {
        let s = WidgetToneLegibility.glassScrimOpacity
        XCTAssertGreaterThan(s, 0.3)
        XCTAssertLessThan(s, 0.8)
        let layers = WidgetToneLegibility.glassLayers + [RGBAColor.black.withAlpha(s)]
        for text in WidgetToneLegibility.glassTexts {
            XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: text, layers: layers), 4.5)
        }
    }

    func testColorfulWidgetStopsPassForEveryTintSwatch() {
        for accent in RGBAColor.tintSwatches {
            let stops = WidgetToneLegibility.colorfulStops(accent: accent)
            for text in WidgetToneLegibility.glassTexts {
                XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: text, layers: [stops.top]), 4.5, accent.hexString)
                XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: text, layers: [stops.bottom]), 4.5, accent.hexString)
            }
        }
        // A dark accent is left exactly as designed.
        let indigo = RGBAColor(hex: "#1C1C6E")!
        XCTAssertEqual(WidgetToneLegibility.colorfulStops(accent: indigo).top, indigo.mixed(with: .white, amount: 0.12))
    }
}

final class DockAccessibilityTests: XCTestCase {
    private func app(_ name: String = "Mail", decoration: AppDecoration = .none, transient: Bool = false) -> DockEntry {
        DockEntry(item: DockItem(content: .app(AppReference(bundleIdentifier: "com.apple.mail", displayName: name))),
                  isTransient: transient, decoration: decoration, shelf: .apps)
    }

    func testLabelIsTheNameAndValueCarriesState() {
        let d = DockItemSpokenDescription(entry: app(decoration: AppDecoration(isRunning: true, badge: "3", progress: 0.42,
                                                                               status: AppStatus(text: "Syncing", tone: .accent))))
        XCTAssertEqual(d.label, "Mail")
        XCTAssertEqual(d.value, "running, 3 notifications, 42 percent, Syncing")
    }

    func testFrontmostLaunchingAttentionAndTransient() {
        XCTAssertEqual(DockItemSpokenDescription(entry: app(decoration: AppDecoration(isRunning: true, isActive: true))).value, "running, frontmost")
        XCTAssertEqual(DockItemSpokenDescription(entry: app(decoration: AppDecoration(isLaunching: true))).value, "opening")
        XCTAssertEqual(DockItemSpokenDescription(entry: app(decoration: AppDecoration(isRunning: true, needsAttention: true), transient: true)).value,
                       "running, not kept in Dock, needs attention")
        XCTAssertEqual(DockItemSpokenDescription(entry: app()).value, "")
    }

    func testStatusSymbolsAreSpoken() {
        let d = DockItemSpokenDescription(entry: app(decoration: AppDecoration(status: AppStatus(text: "", tone: .success, symbolName: "checkmark"))))
        XCTAssertEqual(d.value, "done")
        let call = DockItemSpokenDescription(entry: app(decoration: AppDecoration(status: AppStatus(text: "12:04", tone: .success, symbolName: "phone.fill"))))
        XCTAssertEqual(call.value, "call 12:04")
    }

    func testBadges() {
        XCTAssertEqual(DockItemSpokenDescription.spokenBadge("1"), "1 notification")
        XCTAssertEqual(DockItemSpokenDescription.spokenBadge("99+"), "more than 99 notifications")
        XCTAssertEqual(DockItemSpokenDescription.spokenBadge("•"), "new activity")
        XCTAssertEqual(DockItemSpokenDescription.spokenBadge("New"), "New")
        XCTAssertNil(DockItemSpokenDescription.spokenBadge(" "))
    }

    func testOtherKinds() {
        let trash = DockEntry(item: DockItem(content: .trash), shelf: .apps)
        XCTAssertEqual(DockItemSpokenDescription(entry: trash, trashFull: true).value, "full")
        let folder = DockEntry(item: DockItem(content: .folder(AppFolder(name: "Work", apps: [AppReference(bundleIdentifier: "a", displayName: "A")]))), shelf: .apps)
        XCTAssertEqual(DockItemSpokenDescription(entry: folder).label, "Work")
        XCTAssertEqual(DockItemSpokenDescription(entry: folder).value, "folder, 1 app")
        let widget = DockEntry(item: DockItem(content: .widget(WidgetInstance(extensionID: "x", kind: "weather"))), shelf: .widgets)
        XCTAssertEqual(DockItemSpokenDescription(entry: widget, widgetName: "Weather").label, "Weather widget")
        let window = MinimizedWindowReference(windowID: 1, processID: 2, title: "", app: AppReference(bundleIdentifier: "s", displayName: "Safari"))
        let card = DockItemSpokenDescription(entry: DockEntry(item: DockItem(content: .minimizedWindow(window)), shelf: .apps))
        XCTAssertEqual(card.label, "Untitled window")
        XCTAssertEqual(card.value, "minimised Safari window")
    }
}

final class DockKeyboardNavigationTests: XCTestCase {
    func testArrowsFollowTheDockAxis() {
        XCTAssertEqual(DockKeyboardNavigation.step(for: .right, position: .bottom), .next)
        XCTAssertEqual(DockKeyboardNavigation.step(for: .up, position: .bottom), .previousRow)
        XCTAssertEqual(DockKeyboardNavigation.step(for: .down, position: .left), .next)
        XCTAssertEqual(DockKeyboardNavigation.step(for: .right, position: .right), .nextRow)
    }

    func testMovesWithinAndAcrossRowsWithoutWrapping() {
        let rows = [[1, 2, 3, 4, 5], [10, 11]]
        XCTAssertEqual(DockKeyboardNavigation.target(from: nil, step: .next, rows: rows), 1)
        XCTAssertEqual(DockKeyboardNavigation.target(from: 2, step: .next, rows: rows), 3)
        XCTAssertEqual(DockKeyboardNavigation.target(from: 5, step: .next, rows: rows), 5)
        XCTAssertEqual(DockKeyboardNavigation.target(from: 1, step: .previous, rows: rows), 1)
        XCTAssertEqual(DockKeyboardNavigation.target(from: 5, step: .nextRow, rows: rows), 11)
        XCTAssertEqual(DockKeyboardNavigation.target(from: 1, step: .nextRow, rows: rows), 10)
        XCTAssertEqual(DockKeyboardNavigation.target(from: 11, step: .previousRow, rows: rows), 5)
        XCTAssertEqual(DockKeyboardNavigation.target(from: 1, step: .previousRow, rows: rows), 1)
        // A focused item that disappeared falls back to the first one.
        XCTAssertEqual(DockKeyboardNavigation.target(from: 42, step: .next, rows: rows), 1)
        XCTAssertNil(DockKeyboardNavigation.target(from: nil, step: .next, rows: [[Int]]()))
        XCTAssertEqual(DockKeyboardNavigation.target(from: 1, step: .nextRow, rows: [[1, 2], []]), 1)
    }

    func testReorderDestination() {
        XCTAssertEqual(DockKeyboardNavigation.reorderDestination(from: 2, count: 5, by: 1), 3)
        XCTAssertEqual(DockKeyboardNavigation.reorderDestination(from: 2, count: 5, by: -1), 1)
        XCTAssertNil(DockKeyboardNavigation.reorderDestination(from: 0, count: 5, by: -1))
        XCTAssertNil(DockKeyboardNavigation.reorderDestination(from: 4, count: 5, by: 1))
        XCTAssertNil(DockKeyboardNavigation.reorderDestination(from: 0, count: 1, by: 1))
    }

    func testTextScale() {
        XCTAssertEqual(DockTextScale.factor(step: 3), 1)
        XCTAssertGreaterThan(DockTextScale.factor(step: 7), DockTextScale.factor(step: 6))
        XCTAssertEqual(DockTextScale.factor(step: 99), DockTextScale.factor(step: 11))
        XCTAssertEqual(DockTextScale.size(base: 13, step: 11, iconSize: 48), 28.8, accuracy: 0.001)
        XCTAssertEqual(DockTextScale.size(base: 13, step: 3, iconSize: 48), 13)
        XCTAssertEqual(DockTextScale.size(base: 13, step: 0), 13 * 0.82, accuracy: 0.0001)
    }
}


final class PopupKeyboardNavigationTests: XCTestCase {
    func testGrid() {
        // 10 items, 4 columns: rows 0-3, 4-7, 8-9.
        XCTAssertEqual(PopupKeyboardNavigation.target(from: nil, arrow: .down, count: 10, columns: 4), 0)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 3, arrow: .right, count: 10, columns: 4), 4)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 4, arrow: .left, count: 10, columns: 4), 3)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 0, arrow: .left, count: 10, columns: 4), 0)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 9, arrow: .right, count: 10, columns: 4), 9)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 1, arrow: .down, count: 10, columns: 4), 5)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 5, arrow: .up, count: 10, columns: 4), 1)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 1, arrow: .up, count: 10, columns: 4), 1)
        // Below 7 there's no item 11: go to the last one; from the last row stay.
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 7, arrow: .down, count: 10, columns: 4), 9)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 9, arrow: .down, count: 10, columns: 4), 9)
    }

    func testListAndStrip() {
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 2, arrow: .down, count: 5, columns: 1), 3)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 4, arrow: .down, count: 5, columns: 1), 4)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 2, arrow: .up, count: 5, columns: 1), 1)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 2, arrow: .down, count: 3, columns: 3), 2)
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 2, arrow: .left, count: 3, columns: 3), 1)
        XCTAssertNil(PopupKeyboardNavigation.target(from: nil, arrow: .left, count: 0, columns: 4))
        XCTAssertEqual(PopupKeyboardNavigation.target(from: 12, arrow: .left, count: 3, columns: 3), 0)
    }
}

final class StatusPillStyleTests: XCTestCase {
    func testEveryPillIsLegibleInLightDarkAndIncreasedContrast() {
        for style in StatusPillStyle.allCases {
            for dark in [false, true] {
                for more in [false, true] {
                    let c = style.colors(dark: dark, increaseContrast: more)
                    for surface in StatusPillStyle.surfaces(dark: dark) {
                        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: c.text, layers: [surface, c.fill]), 4.5,
                                                    "\(style) dark=\(dark) more=\(more)")
                    }
                }
            }
        }
    }

    func testStatesDifferInShapeNotOnlyColour() {
        XCTAssertEqual(Set(StatusPillStyle.allCases.map(\.symbolName)).count, StatusPillStyle.allCases.count)
        XCTAssertEqual(ExtensionPillTone.error.pillStyle, .negative)
        XCTAssertEqual(ExtensionPillTone.disabled.pillStyle, .neutral)
    }

    func testGreenTextIsDarkenedOnLightAndKeptBrightOnDark() {
        let light = StatusPillStyle.positive.colors(dark: false).text
        XCTAssertLessThan(light.luminance, RGBAColor.systemGreen.luminance)
        let dark = StatusPillStyle.positive.colors(dark: true).text
        XCTAssertGreaterThan(dark.luminance, light.luminance)
    }
}
