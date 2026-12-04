# Dock, design system and app shell — notes

Owner: worker 4. Paths: `Sources/HarborDesign`, `Sources/HarborUI/Dock`, `Sources/HarborUI/State`,
`Sources/HarborApp`, `Sources/HarborCore/Features/Dock`, `scripts/build-app.sh`, `project.yml`.

## Research (inspiration only, no code copied)
- **DockDoor** (GPL-3, /tmp/ref/DockDoor): preview panels are `NSPanel` with
  `[.nonactivatingPanel, .fullSizeContentView, .borderless]`, `.canJoinAllSpaces/.transient/.fullScreenAuxiliary`,
  `hidesOnDeactivate = false`, `becomesKeyOnlyIfNeeded`. Liquid Glass via `.glassEffect(glass, in: shape)`
  under `#available(macOS 26)` with material fallback (`BlurView.swift`). It also reaches private
  `_Glass` variants via `@_silgen_name`; Harbor deliberately uses only the public `Glass` API.
- **boring.notch** (GPL-3): click-through by toggling `ignoresMouseEvents` from mouse monitors.
- GitHub search "swiftui dock magnification": Kaww/magnification-effect (no licence), BalochCodes/LiquidGlassDock (MIT).
  Both scale icons with distance falloff; Harbor's `Magnification` uses a raised-cosine falloff and
  re-anchors the row on the pointer like the system Dock.
- HoYeonPark1221/LiquidGlassEffects (MIT): shows the public `NSGlassEffectView`; not needed.

## Design decisions
- **One big transparent panel per display edge**, not a panel sized to the dock. Magnified icons, labels,
  folder/stack pop-ups and window previews all live in the same SwiftUI scene, positioned absolutely by the
  pure `DockSceneLayout` (unit tested). The controller makes the panel click-through everywhere except the
  regions the view reports (`DockHostBridge.onInteractiveRegionsChange`): slab (or slab + magnification
  headroom while hovered), open pop-ups, the edit toolbar.
- Panel level = `CGWindowLevelForKey(.dockWindow)` (same as the system Dock) so menus/alerts sit above;
  "Keep above full-screen apps" raises it to `.statusBar`.
- Auto-hide = `AutoHideController` (pure state machine, tests) fed by global/local mouse monitors plus a
  100 ms timer; full-screen/overlap detection from `CGWindowListCopyWindowInfo` once per second.
- Launch/attention bounce are pure curves (`BounceAnimation`) drawn with `TimelineView(.animation)` only
  while bouncing.
- Icons shrink to fit the display (`DockGeometry.fittedIconSize`) like the system Dock.
- Widgets are never magnified; in vertical docks they keep their width and stack along the edge.
- Crash safety: `CrashWatchdog` spawns `/bin/sh` that waits for Harbor's PID; if the clean-exit marker is
  missing it deletes `autohide-delay` and restarts the Dock. Next launch,
  `SystemDockController.restoreIfNeededAfterCrash()` restores the exact snapshot. SIGTERM/SIGINT/SIGHUP
  and Quit restore too.
- Gallery/Settings/Onboarding open in regular titled windows (`AuxiliaryWindows`), switching the activation
  policy to `.regular` while one is open and back to `.accessory` after.
- Added a `HarborKit` library product to Package.swift so the XcodeGen target (project.yml) can link
  every module.

## Untested / risks (could not compile AppKit/SwiftUI on Linux)
- Whole HarborDesign/HarborUI/Dock/HarborApp only syntax-checked. Most likely first-build issues:
  `#if compiler(>=6.2)` + `Glass` API spelling on Xcode 26; result-builder type-check time in
  `DockRootView.scene(size:)`; `onChange(of:initial:)` closures; `NSImage.trashFullName`.
- Hover-ended delivery when the panel flips to click-through: handled with `bridge.pointerInside`.
- `.sheet` from the dock panel (EditModeToolbar's gallery) may look odd on a borderless panel; the
  dock background menu and status menu open the gallery in its own window instead.
- `.popover` (widget style) from a non-activating panel: panel `canBecomeKey` is true and the view
  calls `requestKeyFocus`, but text fields inside may need `NSApp.activate`.
- macOS gives third-party apps no way to reserve screen space, so maximised windows can extend under
  Harbor (same as uBar/LaunchMe). "When overlapped" auto-hide mitigates it.
- Window previews need Screen Recording; without it the cards show a placeholder.
- Ad-hoc signing changes every build, so Accessibility/Screen Recording grants reset; use a stable
  `SIGN_IDENTITY` or the XcodeGen project.

## Review A (self-validation pass, app shell / dock / design)
Read every file in HarborApp, HarborUI/Dock, HarborUI/State, HarborDesign and Features/Dock against the
other modules' public APIs (all cross-module names, labels and access levels matched). Fixed:
- **Click-through could get stuck**: once the panel accepted events, an inactive app receives neither
  global nor local mouse-moved events, so leaving the dock never re-enabled click-through over the
  full-width panel. The 10 Hz timer now re-checks the pointer (`updatePointer`), added in `.common` mode.
- "Show previews" click action opened and immediately closed the preview pop-up.
- `@State` inside `PopupItemButtonStyle` (unsupported in a ButtonStyle) moved into a View.
- `.accessibilityAction(perform:)` does not exist → `.accessibilityAction(.default, _)`.
- `DispatchQueue.main.async(After)` closures calling main-actor code → `Task { @MainActor … }`.
- Explicit `@ViewBuilder` on ViewModifier bodies with branches; `static let` preference default.
- `DockPanel` now declares the required `init?(coder:)`.
- Onboarding finish now hides the system Dock when chosen (it was only applied on the next launch).
- `build-app.sh` failed on macOS bash 3.2 with `set -u` and an empty `ARCH_FLAGS` array.

Remaining risks: SwiftUI hover (`onContinuousHover`) inside a non-activating panel of an inactive
app; `Glass` API spelling under Xcode 26; type-check time of `DockRootView.scene`; the crash
watchdog only removes the 1000 s delay (autohide stays on until the next launch restores the
snapshot); sheets/popovers from the borderless panel may not take keyboard focus.

## Review D (pre-build compile review of Sources/HarborUI)
Read every file in HarborUI (Dock, State, Settings, EditMode, Gallery, Onboarding) and checked each
cross-module symbol (HarborCore, HarborSDK, HarborDesign, HarborPlatform, HarborExtensionHost) for
name, labels, optionality, async/throws, `public` access and actor isolation. All matched. Fixed:
- **Drop loading would not compile with `@Sendable` handlers**: `DockDropSupport.loadURLs` mutated and
  read a captured `var` from `NSItemProvider.loadObject` / `DispatchGroup.notify` callbacks. Values are
  now gathered in a lock-protected `Collector` class.
- **Gallery drags onto the dock**: the dock body now accepts `.plainText` as well as file URLs; strings
  starting with `harbor-widget:` are decoded with `WidgetDragPayload(string:)` and added via `store.add`
  (`DockDropSupport.loadWidgetPayloads`, `DockRootView.handleDockDrop`). Tiles still accept files only.
- **Undo/Redo state**: `DockStore.canUndo`/`canRedo` are now `@Published` (refreshed from a `didSet` on
  `settings`; `replaceSettings`/`deleteSpace` clear editors before changing settings), so the edit
  toolbar's buttons enable/disable reliably.
- `onPreferenceChange` action (`@Sendable` in the macOS 15+ SDK) now writes `@State` through
  `MainActor.assumeIsolated`.
- Gallery `onChange(of:)` switched to the macOS 14 two-parameter form.
- `DockRootView.scene` and `itemView` split into two expressions each (`observingChanges`,
  `interactions`) to reduce result-builder type-check time.

Remaining risks: actor-isolation warnings (not errors in Swift 5 mode) for non-Sendable service
existentials captured by `Task.detached`/`@Sendable` callbacks; drop routing when a widget payload is
released over an app tile (tiles only accept files, so the drop may be refused rather than falling
through to the dock body); `.sheet`/`.popover` focus in the borderless panel; overload resolution for
`.named(...)` coordinate spaces is assumed to behave as in common SwiftUI code.

## Design fidelity (canvas `66675ca0…`: Dock, AppIcon, Main, Styles, States, LiveDock boards)
Every visible difference found between the boards and the code, and what happened to it.

Fixed
- **Slab padding/rim**: canvas pads `pad / pad / pad+2` (extra 2 pt on the edge side for the
  running dots) with a 1 pt border *outside* the padding. Code had symmetric `pad` and counted the
  rim inside. `DockSceneLayout` and `DockGeometry.Metrics` now add `rimWidth` (1) on every side and
  `edgeExtraPadding` (2) on the edge side (tested). Applied on left/right docks too (dots sit there).
- **Slab shadow** `0 24px 60px` had y = 12 → 24; pop-up shadow likewise. Slab inner rim was
  0.55/0.15 → canvas 0.65 top / 0.18 bottom. Pop-ups lacked the `inset 0 1px 0 white 50 %` highlight.
- **Tooltip** lacked its `blur(20px)` backdrop; now a visual-effect layer under the 82 % fill.
  Label appears 80 ms after hover settles (States: "Hover") instead of immediately.
- **Text colours** approximated #1C1C1E / #6C6C70; now exact.
- **Launch bounce**: canvas is three decaying hops of 22/13/6 pt (60 pt icon) at 170 ms up/down;
  code hopped 42 % of the icon every 620 ms. `BounceAnimation` now uses the canvas hops (period
  0.34 s), repeating while launching; attention runs the three hops once (tested). Launch timeout
  lands on a hop boundary.
- **Badge**: canvas pill is `round(0.32 s)` tall, `round(0.19 s)` SF Pro semibold (not rounded),
  `round(0.07 s)` side padding, offset `0.06 s` up *and* right, no white rim, capped at 99+ (States).
  Code used 0.34 s/0.2 s rounded font, 0.04 s vertical offset, a rim and no cap. Now
  `DockIconDecorationMetrics` + `DockBadgeText` (tested).
- **Progress ring** was 50 % of the icon with a 6.5 % stroke; canvas is 22.5/56 with a 3/56 stroke.
  **Progress bar** insets now 7/56 sides, 5/56 bottom (tested).
- **Folder tile**: canvas is a full-size squircle of white 32 % over a blur, 3×3 grid with 13 %
  padding and 4.5 % gaps, the standard icon shadow. Code drew an 84 % inset tile at white 55 %.
- **Remove button**: SF "minus" glyph → canvas 6 × 1.5 pt white bar on the 20 pt graphite circle.
- **Drag lift** (States): scale 1.1, −6°, `0 14px 18px` 35 % shadow (was 1.08, no tilt).
  **Drop target** glows blue and grows to 1.15 (was a black 18 % overlay).
- **Stack fan**: canvas puts thumbnails (34 pt, r 7) on the stack side with a dark
  `rgba(30,30,34,.72)` r 7 label beyond, tilting 3/6/9/12° and stepping out 0/4/10/18 pt at a 36 pt
  pitch. Code had 46 pt icons left, black 55 % capsules, quadratic offset (`StackFanGeometry`, tested).
- **Stack list footer**: system `Divider` → 1 pt `popLine` hairline with canvas spacing; folder pop-up
  bottom padding 14 (was 16).
- **Window previews**: canvas has no title row and exactly one blue 3 pt ring (frontmost, or the
  hovered card); code had an app-name title and a ring only on hover. Placeholder card fill is white.
- **Right-click menus** (LiveDock): "Options" and "View content as" are section headers, not
  submenus; widget menu starts with the widget name.
- Pop-up gap is the canvas 22 pt on every edge (was 18 on vertical docks); magnify spring 160 ms.

Already matching: material fills/borders/dividers/dots for light/dark/clear/tinted, gap 0.16 s,
padding 0.17 s, row gap 0.22 s, radius = widget radius + padding, divider 0.7 s × 1 pt,
dot 4 pt at 0.12 s, tooltip 13 pt/r 8/4×10, folder pop-up 316 wide r 28 with 4 columns and 52 pt
icons, stack pop-up 272 r 24, remove buttons 20 pt at −7/−7, wiggle ±1.3°, badges hidden and dots
hidden in edit mode, preview cards 200 × 128 r 12 in a r 26 container with 14 pt padding.

Left (need data or features outside this scope)
- Folder pop-up "Open in Files" footer: `AppFolder` is a virtual app group with no folder path.
  **Decision (live features pass): skipped.** A "Launchpad-style window" would duplicate the pop-up
  itself; the footer stays out until folders can be backed by a real directory.
- Wiggle is an oscillation (system-like) rather than the canvas's static ±1.3° tilt.
- macOS 26 native glass tints are an approximation of the CSS fills; check on Tahoe.
- "Open at Login" for other apps: **omitted**. `SMAppService` only manages the calling app and its
  helpers; `LSSharedFileList` login items are deprecated (10.11) and no longer reliable; System Events'
  `login item` scripting works but needs an Automation grant and a blocking Apple-event round trip to
  show the checkmark every time the menu opens. Revisit if Apple adds API.

Done in the live features pass (below): status pills, minimised-window cards, ⌘N/⌘H/⌘Q/⌥⌘⎋ hints,
"New Window".

## Live features pass (status pills, minimised windows, global shortcuts, New Window)
Research (per the project rule; GPL = ideas only):
- **soffes/HotKey** (MIT) `HotKeysController` and **sindresorhus/KeyboardShortcuts** (MIT) `HotKey.swift`:
  one `InstallEventHandler` on `GetEventDispatcherTarget()` for `kEventHotKeyPressed`, hot keys
  registered with `RegisterEventHotKey` and a four-char signature, the pressed id read back with
  `GetEventParameter(kEventParamDirectObject, typeEventHotKeyID)`. `CarbonHotKeyService` adapts this
  structure (attributed in the file). No Accessibility/Input Monitoring needed.
- **DockDoor** (GPL-3, ideas only): tracks minimise/deminimise through per-app `AXObserver`s
  (`kAXWindowMiniaturizedNotification`) and keeps thumbnails captured before a window was minimised,
  because ScreenCaptureKit can't capture most minimised windows. Harbor polls instead (below) and
  shows a window glyph when no thumbnail can be captured.
- Searched GitHub for dock "New Window" implementations: none use a public API. Harbor presses the
  app's own menu item through AX (`kAXMenuBarAttribute` → menus → items, `AXMenuItemCmdChar`).

Decisions
- **Status pills**: `AppStatus` (text ≤ 28 chars, tone neutral/accent/success/warning/critical, optional
  SF Symbol) on `AppDecoration.status`. Extensions call `ExtensionContext.setStatus(_:forAppBundleID:)`
  → `ExtensionHost.setStatus` (protocol requirement with a no-op default, so existing hosts compile)
  → `ExtensionRegistry` → `ExtensionHostDelegate.extensionSetStatus` (also defaulted) → `DockStore.statuses`.
  Text draws as a capsule 6 pt beyond the icon on the side away from the screen edge
  (`DockStatusPillMetrics`, 24/12/10 pt at 56 pt, `DesignTokens.Colors.statusPill`); symbol-only statuses
  draw as the canvas's 22 pt corner chip (top-trailing, top-leading when a badge is there). The pill
  hides while the tooltip or a pop-up is shown for that icon, and in edit mode. Web/script bridges
  don't expose it yet (their runtimes are owned by the extension-host work): add a `setStatus`
  host message parsed with `AppStatus.parse`.
- **Minimised windows**: only when `minimizeIntoIcon` is off. `MinimizedWindowsMonitor` (HarborCore,
  tested with fakes) polls `WindowProviding.windows(forProcessID:)` for running apps every 2 s on a
  utility queue, only while enabled; `refreshSoon()` after Harbor's own minimise/restore/close.
  `MinimizedWindowShelf.merge` keeps the order windows were minimised in, max 8 cards.
  `DockLayoutEngine` inserts them as transient `DockItemContent.minimizedWindow` entries before Trash
  (adding a divider when none exists); `DockEditor` refuses and strips them, so they're never saved.
  Clicking a card calls `WindowService.focus` (un-minimises + raises). Cost: one AX query and one
  `CGWindowListCopyWindowInfo` per running app per tick; switch to AXObservers if it shows in profiles.
- **Global shortcuts**: `DockBehaviour.globalHotKeys` (default on). ⌥⌘D = show/hide Harbor
  (`DockWindowManager.setHidden`), ⌥⇧⌘D = edit mode (unhides first). ⌥⌘D is also macOS's own
  "Turn Dock Hiding On/Off"; if the system keeps it, the user turns it off in Keyboard Shortcuts →
  Launchpad & Dock (Settings footer says so). Conflicts (`eventHotKeyExistsErr`) show next to the toggle.
- **New Window**: `AppControlling.openNewWindow(_:processID:)` (defaulted requirement).
  `WorkspaceAppController` activates the app and presses "New Window"/"New Finder Window" or ⌘N in
  File/Shell (`NewWindowMenu`, tested); without AX or a match, it reopens the app with
  `NSWorkspace.OpenConfiguration(createsNewApplicationInstance = false)`, which creates a window only
  for apps that have none. AppleScript ⌘N was rejected (Automation prompt, focus races).
- **Shortcut hints**: `.keyboardShortcut` on the context-menu buttons (⌘N, ⌘H, ⌘Q, ⌥⌘⎋), which
  shows them like the system Dock; they only act while the menu is open.

## Review N (pre-build compile review: Dock, State, HarborDesign, HarborApp)
Read every file in scope after the design-fidelity and new-settings changes; checked each
cross-module symbol against HarborCore/HarborSDK/HarborPlatform/HarborExtensionHost sources.

Fixed
- **`Rect` is ambiguous** wherever a file imports AppKit/SwiftUI/Foundation *and* HarborCore:
  MacTypes.h (re-exported by Foundation) declares the QuickDraw `struct Rect` (top/left/bottom/right).
  Reproduced on Linux with a Clang stand-in module: `error: 'Rect' is ambiguous for type lookup`.
  HarborUI now has `typealias Rect = HarborCore.Rect` (DockRootView.swift; the module's own alias
  wins over imports, verified); HarborApp's `DockWindowManager` qualifies `HarborCore.Rect(...)`.
  **Outside this scope, same error**: `HarborPlatform/Windows/WindowService.swift` (lines 39, 58, 66)
  and `HarborPlatform/Displays/ScreenDisplayService.swift` (line 28) use bare `Rect` and need the
  same alias or qualification. (Inside HarborCore itself it is fine: a module's own decls win.)

Verified (no change)
- `DockStore`/`DockServices` type-check on Linux against the real HarborCore with a minimal
  SwiftUI stand-in (`ObservableObject`, `@Published`, `Array.move(fromOffsets:toOffset:)`).
- Every memberwise init used across files (tiles, pop-ups, `WindowThumbnailCard`): no plain
  `private var` with a default (that would make the init private; wrapped `@State`/`@StateObject`
  privates are fine, verified on Linux).
- `[weak self]` + `Task { @MainActor in self?… }` and `{ [weak self] in …$0… }` compile in Swift 5 mode.
- New settings plumbing (`resolved(systemIsDark:)`, `iconStyle`, `cornerStyle`, `widgetRowHeight`,
  `minimizeIntoIcon`, `increaseContrast`, `glassOpacity`) matches HarborCore signatures; all
  `switch`es over HarborCore enums are exhaustive; `DockSceneLayout` is `Equatable` for `.animation(value:)`.
- No public type name in HarborCore/SDK/Design/Platform/ExtensionHost/Widgets collides with
  another imported module or SwiftUI/AppKit (besides `Rect` above).

Remaining risks (unchanged): `.named(...)` overloads for `DragGesture`/`onContinuousHover`/`frame(in:)`
(CoordinateSpace vs `some CoordinateSpaceProtocol`) are assumed to resolve as in common code;
Sendable warnings for service existentials captured by `Task.detached`.

## Wallpaper-matched tint (2026-12-04)

Settings → Appearance → "Match wallpaper colour" (`DockAppearance.matchWallpaperTint`). Applies only when the
material is Tinted; turning it on switches to Tinted (like picking a swatch). The user's tint stays the fallback.

Research (GitHub, before implementing):
- UIImageColors (MIT, jathu/UIImageColors): counted-set histogram of a downsampled image; skips "black or white"
  pixels (all channels < 23 or > 232) when picking the background colour. Cut-offs adopted.
- node-vibrant (MIT, Vibrant-Colors/node-vibrant, port of Android Palette): scores swatches by population plus
  saturation/luma targets. Adopted the idea of nudging the population score towards saturated buckets.
- ColorThiefSwift (MIT, yamoridon/ColorThiefSwift): MMCQ quantisation. Considered; a 512-bucket histogram on a
  48 × 48 thumbnail is enough for a single tint and simpler to test.
- Ice (GPL-3.0, jordanbaird/Ice, ideas only): its menu bar colour manager recomputes the average colour on
  `NSWorkspace.activeSpaceDidChangeNotification`, `didChangeScreenParametersNotification` and a short timer,
  because there is no reliable wallpaper-changed notification. Same triggers here, with a 3-minute timer.
No code was copied; `WallpaperTint` is an independent implementation.

Design:
- `HarborCore/Features/Dock/WallpaperTint.swift` (pure, tested in `DockWallpaperTintTests`): RGBA buffer →
  histogram (8 levels/channel) skipping transparent/near-black/near-white pixels → bucket score
  `population × (1 + 1.5 × saturation)` → mean of the winning bucket's pixels → saturation × 1.2 (cap 0.85) →
  HSL lightness clamped to 0.32…0.62 so white and dark labels stay legible on the glass. The quarter of the
  image nearest the dock edge counts 3×, since that is what the glass sits on. nil when nothing usable is left
  (pure black/white picture) → the user's tint.
- `WallpaperTintCache`/`WallpaperSampleKey`: per-screen cache keyed by picture path + modification date, so the
  periodic check is a URL lookup and a `stat` per display; only a changed key decodes.
- `HarborPlatform/Displays/WallpaperSampler.swift`: `NSWorkspace.desktopImageURL(for:)` → ImageIO thumbnail
  (≤ 64 px, subsampled decode) → 48 × 48 sRGB RGBA bitmap, off the main thread.
- `HarborApp/WallpaperTintObserver.swift`: triggers are Space change, wake, screen parameters, display list, the
  undocumented `com.apple.desktop`/`BackgroundChanged` distributed notification (when it fires), settings changes
  (toggle, material, dock edge) and a 3-minute timer; bursts coalesce for 0.4 s. Does nothing (and clears the
  tints) while no Space uses the wallpaper tint.
- `DockStore.wallpaperTints` (keyed by physical display id) feeds `effectiveAppearance(forDisplay:screen:)`; each
  dock panel passes its own display as `screenID`, so per-display docks get their own wallpaper's colour even
  when they share a Space. Previews and the edit toolbar use the main display's colour.

Untested / risks: `desktopImageURL` returns nothing readable for aerial/video wallpapers and some dynamic ones
(fallback: user tint). Per-Space wallpapers on one display are picked up on the Space-change notification after
a 0.4 s delay; if macOS swaps the picture later than that, the 3-minute check catches it.

## Runtime trace (first-launch walk-through, 2026-12-04)

Mental execution of launch → dock → interaction → quit against the code, looking for logic
that type-checks but would make the first run fail or feel broken. Fixed items have a test
where the logic is pure (`DockGeometryTests`).

**Traced and found sound.** `HarborMain` (accessory policy) → `AppDelegate`: crash restore
before any hiding, Safe Mode, `JSONFileSettingsStore.load()` returns defaults when no file
exists, the system Dock is only hidden after onboarding (the completion handler hides it,
since `updateBehaviour` only acts on changes). Dock panels: `sizingOptions = []` and a
`GeometryReader` root, so the panel frame comes only from `DockGeometry.panelFrame` (no
fitting-size loop, no zero size). Click-through regions are panel-space rects converted
with the panel frame; when auto-hidden the slab's rects sit beyond the screen edge, so the
hidden dock never blocks clicks. Auto-hide is driven by the 0.1 s timer (deadlines fire
without input); the reveal strip is 2 pt plus 1 pt slack. Gallery adds go through
`store.add`, which republishes `settings`, so a new widget appears at once. Settings apply
live through `store.objectWillChange` → `layoutPanel`. Quit (menu, `NSApp.terminate`,
SIGTERM/SIGINT/SIGHUP) saves, then restores the exact snapshot and removes it.

| # | Bug | Fix | Residual risk |
|---|---|---|---|
| 1 | Harbor is never active and the panel is not key, so `NSHostingView` would spend the first click on focusing the window: icons needed two clicks. | `DockHostingView` overrides `acceptsFirstMouse` → `true`. | Verify single-click launch on a Mac. |
| 2 | A folder/stack pop-up opened by a click never closed when the user clicked elsewhere (clicks go to other apps), and `popup != nil` pins the dock open, so an auto-hiding dock stayed up forever. | Global mouse-down monitor → `DockHostBridge.reportOutsideClick()` → `model.close()` (only bumps while a pop-up is open). | Clicks on Harbor's own windows (Settings) don't close it. (Esc now does: see Accessibility review.) |
| 3 | Pop-ups are drawn inside the panel and clipped by it. A stack in list view (up to 12 × 46 pt rows + chrome ≈ 650 pt) and folders over 16 apps were taller than the 438 pt above the icons; on side docks the 380 pt headroom clipped window previews (~712 pt wide) and the stack grid (382 pt). | Stack lists scroll past 320 pt, folders over 16 apps scroll at 344 pt; `DockGeometry.popupHeadroom(for:)` = 460 bottom / 720 sides; side-dock pop-ups are clamped with their estimated height via `DockGeometry.clampedPopupCenter` (tests). | Fan labels are unbounded in width; heights are estimates. |
| 4 | Edit toolbar "Add Widget" presented a `.sheet` on the borderless, non-activating dock panel (attached to the panel's top edge, no keyboard focus). | Toolbar takes `onAddWidget`; the dock passes the host's gallery window. | — |
| 5 | Hiding the system Dock restarts it and changes every screen's `visibleFrame`; `DockWindowManager` compared whole `DisplayInfo`s and rebuilt every panel (flicker, lost pop-up/hover state) at launch and after onboarding. Conversely, switching Mirrored ↔ Separate Spaces kept panels whose Space mapping is fixed at creation, so the change did nothing until a display change. | Same display → `controller.update(display:)` in place; rebuild when `spaceDisplayID` for the mode differs. | — |
| 6 | `bridge.panelSize` (a `@Published`) was assigned on every store change and, in follow-the-pointer mode, every mouse move, re-rendering the dock each time. | Assign only on change. | Follow-the-pointer still runs `layoutPanel` per move (cheap). |
| 7 | Context menus didn't pin the dock (`contextMenuOpen` was never set): with auto-hide on, the dock slid away under an open menu. | `NSMenu.didBegin/EndTrackingNotification` pin the dock while any Harbor menu tracks (stubs gained the two names). | The status-item menu also pins it (harmless). |
| 8 | A reorder drag that left the dock's regions flipped the panel to click-through mid-drag. | A left press that began on the panel keeps it taking events until release. | — |
| 9 | Global shortcuts: cancelling a Carbon hot key unregistered it asynchronously, so re-registering on a settings change hit `eventHotKeyExistsErr` ("already taken") and then the old one was removed too: ⌥⌘D lost until relaunch. | Unregister synchronously on the main thread. | macOS's own ⌥⌘D may still win (documented). |
| 10 | Edit Dock from the menu bar while the dock was hidden with ⌥⌘D showed nothing. | Unhide first. | — |
| 11 | Crash guardian deleted `autohide-delay` after any unclean exit, even when Harbor wasn't hiding the Dock: a user's own delay was wiped with no snapshot to restore it. | Acts only when the delay is Harbor's 1000 s; also clears the 0 s time modifier. | After a crash the Dock auto-hides (default delay) until Harbor's next launch restores the snapshot. |
| 12 | Onboarding at launch: an LSUIElement app that has just switched to `.regular` can lose its first activation, leaving the window behind. | `present` repeats activate + key once on the next run-loop pass if the window isn't key. | Needs a Mac to confirm. On ≤ 800 pt-tall screens a two-row dock (level 20) can overlap the centred onboarding window's bottom buttons. |

Other residual risks to check on a Mac: SwiftUI hover tracking in a non-key panel of an
inactive app (DockDoor relies on the same); whether `ignoresMouseEvents` toggling at 10 Hz
is fast enough for quick flicks into the dock; `frontmostIsFullScreen` treats a window the
exact size of the screen as full screen.

## Accessibility review (two passes, 2026-12-04)

Goal: every Harbor surface usable with VoiceOver and the keyboard alone, honouring Reduce Motion,
Reduce Transparency and Increase Contrast, with text at WCAG AA (4.5:1, 3:1 for non-text parts).
Pure logic lives in `Core/Features/Accessibility/` and is tested (`AccessibilityTests.swift`,
`WidgetAccessibilityTests.swift`); views only apply it. Nothing below has been heard through VoiceOver
yet: Harbor has never run.

**Contrast method.** Glass has no fixed colour, so `ContrastMath.worstCaseRatio` flattens every
translucent layer over a black-to-white backdrop sweep and keeps the lowest ratio. Solvers then change
colours by the least amount: `minimumScrim` (a smoke layer), `darkening`/`legibleFill` (a fill behind
white text), `legibleText` (a coloured label mixed toward black or white, whichever needs less).

### Pass 1: dock, design system, keyboard (commits 53829c7, ce2c0d1, d3da082)

- Dock items: the name is the label and the live state is the value (`DockItemSpokenDescription`:
  running/frontmost/opening, badge spoken as "3 notifications", progress %, status pill symbol and text,
  "not kept in Dock"), so state changes don't repeat the name. Open is the default action; Show Windows,
  Hide, Quit, Keep in Dock, Empty Trash, Edit Widget, and in edit mode Move Left/Right and Remove are
  named actions (moves and removals are announced). The dock is one labelled container (toolbar role on
  the hosting view) with the dock menu as actions; pop-ups and edit tools read first; the tooltip is hidden.
- Fixed: `.position` was applied before the hit shape and accessibility modifiers, so every tile's hit
  and VoiceOver frame was the whole panel.
- Keyboard: ⌃F3 (`HarborHotKeyAction.focusDock`) makes the non-activating panel key without activating
  Harbor and focuses the frontmost app's icon. Arrows follow the dock's axis (`DockKeyboardNavigation`,
  no wrap), ⌥-arrows reorder in edit mode, Return/Space open, Delete removes in edit mode, Escape closes
  the pop-up, then edit mode, then hands the keyboard back. Focus ring: 3 pt white inside 3 pt blue.
- Reduce Motion (Harbor switch or macOS): no magnification, no drag tilt or springs, opacity-only pop-up
  transitions, a soft pulse instead of the launch bounce, steady attention glow, ticking clock hand.
- Contrast: tooltip solid with a border under Increase Contrast and solid under Reduce Transparency; pop-over
  and glass honour Harbor's own switches too; Glass-tone widgets get a computed smoke layer
  (`WidgetToneLegibility.glassScrimOpacity`); Colourful stops darken for light accents; badge red
  #E0241A; status pill colours darkened for white text. Label sizes follow the system text size
  (`DockTextScale`). `HarborAccessibilityOptions` merges Harbor's switches, NSWorkspace and SwiftUI.

### Pass 2: widgets, pop-ups, edit mode, settings and extensions

- **Widgets.** `WidgetSpokenSummary` gives each built-in widget a label and a live value: Clock ("10:13 PM,
  Tuesday, November 14; London 22:13…"), Now Playing (title by artist, playing/paused, "1 minute 23 seconds
  of 4 minutes 3 seconds"; durations are spelled out because VoiceOver reads "12:30" as a time), Calendar
  (date, next event and how many more), Weather (city, temperature, condition, high/low, next hours on L),
  System Stats (the metrics the variant shows), Focus Timer (phase, running/paused/ready, time left,
  session), the pet (mood, what it's doing, hunger, snacks), GIF (file, animated/still/paused). The
  informational part is one element; duplicate text is hidden; controls stay labelled buttons and are also
  actions on the summary (Play/Pause, Next/Previous track, Feed, Skip, Reset, Choose Image), because the
  Small size hides most buttons. The track position is adjustable (VoiceOver adjust seeks 10 s).
- **Widget motion.** Under Reduce Motion the GIF holds its first frame with a play badge (a click or the
  "Play Animation" action plays it anyway); the pet stops walking, bobbing and flipping; the gallery's
  previews honour the system setting as well as Harbor's.
- **Widget contrast.** Red weekday and orange seconds are adjusted per tone (`WidgetToneLegibility.accentText`),
  the "today" circle darkened, the weather widget's day sky darkened so white text (down to the 85 % hour
  labels) passes, the Light tone's tile made opaque (at 92 % a dark dock showing through dropped its grey
  text to 3.9:1) and the SDK's light secondary text raised from 60 % to 75 % (3.3:1 → 4.8:1). A test checks
  every tone's text colours on every tone surface for every accent swatch.
- **Pop-ups.** Folder, stack (list, grid, fan) and window-preview pop-ups take keyboard focus: arrows move
  (`PopupKeyboardNavigation`, grid-aware), Return/Space open, Escape closes; the focused item gets the dock's
  focus ring and window cards show their close/minimise buttons. A folder or stack opened with the mouse makes
  the panel key so this works without ⌃F3, and hands the keyboard back when it closes (not when it closed by
  opening something or by a click elsewhere, which already move the keyboard). With ⌃F3 focus, closing returns
  focus to the icon that opened it. Pop-ups are labelled containers with header titles; stack files speak size
  and age and offer Show in Finder; folder apps say "running" and offer Remove from Folder.
- **Edit mode** makes the panel key, so ⌘Z/⇧⌘Z, Return (Done) and Escape work without ⌃F3. An Escape no view
  handled reaches `DockPanel.cancelOperation` → `DockHostBridge.requestCancel()` → the same Escape ladder.
  Widget style pop-over: header, rows read with their titles, selected default accent, legible Remove button.
- **Settings, gallery, onboarding, extensions.** Pane headers, sheet and pop-over titles, preset and extension
  names are headers. Status pills (`StatusPillStyle`, `HarborStatusPill`) carry a symbol per state and text in
  the pill's hue solved to 4.5:1 in light and dark, with an outline under Increase Contrast; warning lines use
  `HarborStatusLabel` instead of plain orange/red captions; the permission sheet writes the risk out. Extension
  rows got a real "Show details" button (the row was only a tap gesture), labelled actions, and only the icon
  dims when disabled. Buttons that act on something name it ("Allow Calendars", "Revoke Location"). Capsule
  buttons: the prominent blue is darkened for white text, link/destructive text legible in dark mode; the
  Discover banner's button sits on dark glass. The Accessibility pane shows live macOS values and lists the
  keyboard commands.

### Residual risks (check on a Mac, Docs/TESTING.md section 13)

- SwiftUI on macOS may read a `.contain` container's value differently from iOS; the widget summaries are on
  leaf elements to avoid depending on it, but the dock item's own value (from pass 1) wraps them.
- Making the non-activating panel key for pop-ups and edit mode: the frontmost app should stay active and get
  the keyboard back on Escape/close (`endKeyboardFocus` re-activates it). If an app refuses key status, the
  order-out/in fallback runs. With several docks (one per display), each panel asks for key in edit mode;
  the last one wins.
- `cancelOperation` relies on Escape travelling the responder chain from `NSHostingView` to the panel when no
  SwiftUI view is focused.
- `.focusable` on Buttons in pop-ups may add a second focus stop when Full Keyboard Access is on.
- Weather's darker day sky and the opaque Light tone change the canvas look slightly; the contrast tests pin
  the minimum change, not the design.
- Extension widgets (script, web, native) get the host's labels only; their content is the extension
  author's responsibility (EXTENSIONS.md could ask for `accessibilityLabel`s).
- Dynamic Type: only the dock's own labels scale; widget text follows the widget size (S/M/L) by design.
- Not covered: VoiceOver rotor headings in Settings rely on SwiftUI's Form mapping; colour-blind simulation
  was not run (states now carry symbols and words, so they shouldn't depend on hue).
