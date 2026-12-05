# Architecture and code-quality review

Scope: all of `Sources/` (about 23.4k lines in 9 modules) on `claude/project-thread-ovzw0d`, reviewed
as a principal engineer for layering, duplication, dead code, naming, file size, documentation,
error handling, logging and testability. Accessibility and security passes ran at the same time on
the view, runtime and platform folders, so changes there were kept to tiny, mechanical edits. Larger
items are listed as follow-ups.

Validation for every change: `scripts/linux-check.sh` (syntax check plus 363 HarborCore tests) and
`scripts/stub-typecheck.sh` (all modules type-checked against SDK stand-ins). Both pass. Nothing
has been built or run on macOS yet.

## 1. Architecture diagram check

| Claim (README, ARCHITECTURE, Package.swift) | Result |
|---|---|
| Lower layers never import higher ones | **Holds.** SwiftPM enforces the target graph; every `import` matches a declared dependency. |
| HarborCore is Foundation-only | **Holds.** 69 files, all `import Foundation` only. |
| HarborSDK is the only thing third parties need | **Holds.** It re-exports HarborCore (`@_exported`). |
| Built-in widgets use only what the SDK gives extensions | **Did not hold. Now fixed.** HarborWidgets imported HarborPlatform to cast `services.weather` to `WeatherService`. The dependency has been removed. |
| UI reaches the system only through service protocols | **Mostly holds.** The exceptions are listed in 2.1. |
| ARCHITECTURE.md type names | **Were stale. Now rewritten.** The doc named `DockViewModel`, `DockView` and `ExtensionDiscovery`, which do not exist; the real names are `DockStore`, `DockRootView` and `ExtensionScanner`. |

## 2. Findings by severity

### High (fix before first release)

1. **Shared mutable weather city (fixed).** `WeatherService.cityOverride` was global state on a
   service that every extension with the weather permission shares. The built-in widget set it by
   downcasting. A third-party extension could do the same and change the city in another
   extension's widget. The city is now an argument: `WeatherProviding.currentWeather(unit:city:)`.
   `currentWeather(unit:)` still works through a default.
2. **Downcasts from a protocol to a platform class in the composition layer.**
   `AppDelegate` uses `(services.systemDock as? SystemDockController)?.restoreIfNeededAfterCrash()`.
   This is the same pattern as item 1: the behaviour is missing from the protocol, so fakes and
   tests can't exercise it. Follow-up: add `restoreIfNeededAfterCrash()` to `SystemDockControlling`
   (it is in HarborApp, which another pass is editing).

### Medium

#### 2.1 Platform API use outside HarborPlatform
| Where | What | Recommendation |
|---|---|---|
| HarborUI/Onboarding/OnboardingView `readSystemDockApps()` | `CFPreferencesCopyAppValue("persistent-apps", "com.apple.dock")` in a view | Move to `SystemDockControlling.persistentApps()` (the parsing is already pure: `SystemDockImporter`). |
| HarborUI/Settings/AccessibilitySettingsPane | `NSWorkspace.accessibilityDisplayShould…` and `NSWorkspace.open(url)` | Use SwiftUI `@Environment(\.accessibilityReduceMotion)` and related values, and `PermissionsProviding.openSystemSettings` / `SystemSettingsLinks`. |
| HarborUI/Dock/DockTiles | `NSWorkspace.shared.icon(for: .folder)` fallback | Add `IconProvider.folderIcon(size:)`. |
| HarborUI (DockTiles, DockPopups, SpacesSettingsPane, OnboardingView) | `IconProvider.shared` singleton | This is a documented contract, but it makes views untestable and preview-hostile. Inject an icon provider through the SwiftUI environment. A protocol can't live in HarborCore because it returns `NSImage`; put it in HarborDesign. |
| HarborApp/DockWindowController | `CGWindowListCopyWindowInfo`, `frontmostApplication` for "hide when overlapped" | Move to `WindowProviding` (or a small `WindowOverlapProviding`) in HarborPlatform; the overlap maths is already pure. |
| HarborApp/SystemAppearanceObserver, WallpaperTintObserver | `DistributedNotificationCenter`, `UserDefaults.globalDomain` | Acceptable in the composition root. Moving them to HarborPlatform would let the app target drop direct AppKit observation. |
| ClaudeStatusPlugin | `NSWorkspace.openApplication`, `NSPasteboard`, `FileManager.setAttributes` (chmod of the hook script) | Use `ExtensionContext.services.appControl` to open the app, as a third-party extension would. Pasteboard and file I/O inside its own support folder are fine. |
| HarborExtensionHost (ExtensionRegistry, ExtensionsSettingsView) | `NSWorkspace.open`/`activateFileViewerSelecting` | Low risk. Route through `AppControlling.revealInFinder`/`openFile` if the host gets an `appControl` dependency. |
| HarborExtensionHost/Runtimes/ScriptRunner, HarborApp/CrashWatchdog | `Process` | Inherent to the script runtime and watchdog. Consider reusing `ProcessRunner` (HarborPlatform) logic through a Core protocol so there is one timeout and kill implementation. |

#### 2.2 Oversized types (split without behaviour change; deferred because other passes are editing these files)
- **`DockRootView` (~880 lines).** Proposed split into `DockRootView.swift` (body, scene),
  `DockRootView+Geometry.swift` (`fittedMetrics`, `main/crossExtent`, `sceneLayout`, anchors and
  clamping), `DockRootView+Actions.swift` (activate/open/bring-forward/minimise/new window/trash),
  `DockRootView+Reorder.swift` (`reorderGesture`, ~120 lines), `DockRootView+Accessibility.swift`,
  and `FileDropModifier.swift`. Some private members become `fileprivate`/internal. Further pure
  pieces to move to HarborCore with tests: `mainExtent`/`crossExtent` (onto
  `DockGeometry.Metrics`, taking `isVertical`), `estimatedLength(popup:)`, `toolbarAnchor`/`farPoint`
  (a `DockPopoverPlacement` value type), and the accessibility label composition (a
  `DockTileAccessibility.label(...)` builder; `spokenSymbol` is pure).
- **`ExtensionRegistry` (~675 lines, one class doing discovery, activation, host API, health,
  developer mode and views).** Split by extension file: `+Discovery`, `+Activation` (`syncActivation`,
  `makeInstance`, `makeContext`), `+HostAPI` (the `ExtensionHost` conformance and decorations),
  `+Health` (failures, Safe Mode, toasts), `+DeveloperMode` (watcher, debounce). Stored state stays
  in the main file. `makeContext`'s grant gating is already pure (`ExtensionPolicy.grants`).
- `ExtensionsSettingsView` (580), `DockTiles` (505) and `WidgetModels` (471, six models in one file)
  should be split one type per file.

#### 2.3 Error handling
- `DockStore` set `lastError` directly in five places, so those errors were never logged.
  **Fixed:** all of them now go through `reportError(_:)`.
- These surfaces show errors inline on purpose, so they stay as they are: the Behaviour pane's
  restore message, stack pop-up read errors, the weather widget's error state, and hot-key
  problems (`setHotKeyProblems`). `PresetFilePanels` uses its own `NSAlert`. That is acceptable for
  modal file flows, but it does not log; route it through `reportError` or a logger.
- There are 70 `try?` uses. Most are justified (best-effort cache and cleanup). Review those in
  `HarborApp/CrashWatchdog` and `AppContainer` (`createDirectory`): a failure there should at least
  be logged, because it silently disables crash recovery or extension storage.

### Low

- **Duplication**
  - Colours: `WidgetPalette` repeated four `RGBAColor.system*` literals. **Fixed** (it now uses
    `Color(rgba:)`).
  - Status colours are still spread across modules: `DesignTokens.Colors.badge` #FF3B30,
    `WidgetPalette.red` #FF3B30, `RGBAColor.systemRed` #FF453A, and the `ExtensionPillTone.colors`
    literals. Follow-up: one semantic palette in HarborDesign (`DesignTokens.Colors`), using the
    light and dark variants deliberately.
  - Key-value stores: `UserDefaultsKeyValueStore` was unused. **Removed** (also from
    CONTRACTS.md). The remaining stores are `FileKeyValueStore` (production) and
    `InMemoryKeyValueStore` (tests).
  - Icons: `IconProviderBridge` duplicated `IconProvider.shared`. **Removed.**
  - Formatting: `DockPopups` builds `ByteCountFormatter` and `RelativeDateTimeFormatter` per row,
    `ClaudeViews` builds a `RelativeDateTimeFormatter` per render, and `"\(Int(p * 100)) percent"`
    appears in two views. Move these to `WidgetFormat` (or a `FileEntryFormatting` helper) in
    HarborCore with tests, and cache the formatters.
  - Stack sort titles and `isMagnifiable` lived as statics in `DockRootView`. **Moved** to HarborCore
    (`StackSort.title`, `DockItemContent.isMagnifiable`) with tests.
- **Dead or unused public API:** `ExtensionRegistry.installExample` (a one-line wrapper with no
  callers), `ExtensionRegistry.setLatestVersion` (no update checker yet), `RowMode.rowCount`,
  `AppReference.appStore`, `DockDecorationMetrics.thumbnailRadius`, `PresetDocument.typeIdentifier`
  (Info.plist should use it), and `DesignTokens.Spacing.xxs/xs/xl/xxl` (views use literals instead).
  The `Fake*` services in HarborCore have no callers outside their own file. Use them in previews
  and tests, or move them to a test-support target.
- **Naming:** British spelling in types (`DockBehaviour`, `BehaviourSettingsPane`) but American in
  APIs (`minimize`, `color`). Keep it, because the names are persisted and part of the contract, but
  don't add more mixed spellings. `FakeLaunchAtLogin` lacks the `Service`/`Controller` suffix that
  the other fakes have. Service class suffixes vary (`*Service`, `*Controller`, `*Provider`),
  although the protocols are consistent (`*Providing`, `*Controlling`).
- **Doc comments:** every service protocol now has one. About 100 public HarborCore types still
  have none, mostly self-describing model enums (`ServiceModels.swift`, `Appearance.swift`,
  `Behaviour.swift`) and the fakes.
- **Logging:** consistent. Everything goes through `HarborLogger`, and the only `print` is in
  `PrintLogger`. Categories are ad hoc strings (`"app"`, `"dock"`, `"store"`, `"system-dock"`, …);
  a `LogCategory` constant enum would prevent typos.
- **Singletons:** `IconProvider.shared`, `ActivityMonitor.shared`, `SystemActivityObserver.shared`,
  `WidgetActivity.shared`. The activity monitor is a reasonable process-wide fact, but inject it
  where tests need control.
- **`try!`:** only two, on constant regexes in `ManifestValidator`. They are covered by tests and
  acceptable.

## 3. What changed in this review (all behaviour-preserving)

| Commit | Change |
|---|---|
| Core: document service protocols; remove `UserDefaultsKeyValueStore` | Doc comment on every protocol, naming its macOS implementation; dead store removed; CONTRACTS.md and notes updated |
| DockStore: route errors through `reportError` | User-visible errors are now always logged |
| Core: `isMagnifiable`, `StackSort.title` | Pure logic moved out of `DockRootView` into HarborCore, with tests |
| UI: one icon path | `IconProviderBridge` removed; About pane reveals the settings file via `AppControlling.revealInFinder`; unused `HarborPlatform` imports dropped from `DockRootView` and `WindowPreviewPopup` |
| Widgets: reuse `RGBAColor` system colours | No duplicated hex literals |
| Widgets no longer depend on HarborPlatform; weather city per call | Package.swift and stub-typecheck graph updated; `WeatherProviding.currentWeather(unit:city:)`; `FakeWeatherService.lastCity`; test added |
| Docs | ARCHITECTURE.md rewritten to match the code; this file |

## 4. Recommended follow-ups (in order)
1. Add `restoreIfNeededAfterCrash()` and `persistentApps()` to `SystemDockControlling`; remove the
   downcast in `AppDelegate` and the `CFPreferences` read in `OnboardingView`.
2. Split `DockRootView` and `ExtensionRegistry` as described in 2.2, once the accessibility and
   security passes have landed, so their diffs aren't disturbed.
3. Move the remaining pure view logic to HarborCore with tests: tile accessibility labels, pop-up
   placement, file-row metadata formatting.
4. Inject icons through an environment-provided `AppIconProviding` (in HarborDesign); drop direct
   `IconProvider.shared` use from views.
5. Consolidate semantic colours in `DesignTokens.Colors`; migrate `ExtensionPillTone.colors` and
   `WidgetPalette` reds and oranges to it.
6. Move window-overlap detection from `DockWindowController` into HarborPlatform behind a protocol.
7. Add a `LogCategory` enum, and log (not just `try?`) failures in `CrashWatchdog` and
   `AppContainer` setup.
8. Make a decision on the unused public API in section 2 (delete it or wire it up). Add doc comments
   to the remaining public HarborCore types.

## Review Z4 (diff 614a175..7b39c93: per-widget settings, tap/drop hooks, HarborCLI)

Checked against the real macOS 14 SDK / Swift 6 compiler in Swift 5 mode, beyond what the stubs
catch: AppKit/SwiftUI/WebKit/Foundation signatures, availability, isolation, Process/Pipe use,
name clashes, the `#if os(macOS)` branch of HarborCLI (never compiled on Linux), Package.swift.
No compile errors found. The generated native template (`harbor new native`) type-checks
against the stubs too.

Fixed:
- `FileDropModifier` (DockRootView) chose between `content.onDrop(...)` and `content` with
  `if !store.isEditing && registry.acceptsDrop(...)`. Changing branches changes view identity, so
  toggling edit mode rebuilt every drop-accepting widget (web page reloaded, widget state reset).
  Now always `onDrop`, with no drag types when not accepting.

Verified OK (no change): `DistributedNotificationCenter` post/observe signatures and
`MainActor.assumeIsolated` on a `.main` queue observer; `WKWebView.evaluateJavaScript(_:completionHandler: nil)`;
`NSView.unregisterDraggedTypes()`; two-argument `onChange(of:)` (macOS 14); `isatty`/`setvbuf`/`stdout`
and `getpgid`/`killpg` via Foundation on Darwin; HarborCLI depends on HarborCore only, product
`harbor-cli`, no AppKit import; new public HarborCore names don't clash with Apple frameworks.

Unsure (needs a Mac):
- Web widgets with `harbor.onTap`: a mouse click reaches the page (JS click → tap listeners) and may
  also fire the dock tile's `.onTapGesture` → `registry.handleTap` → host `tap` event, i.e. two tap
  events per click, depending on whether SwiftUI's parent tap gesture sees clicks consumed by an
  `NSViewRepresentable`. Check with the world-clock example (it toggles 12/24 h per tap).
- `webView.unregisterDraggedTypes()` (manifest `"onDrop": true`): assumes WebKit doesn't
  re-register later (e.g. on window change); if it does, the page takes the drop instead of the dock.
- Script hooks with `refreshAfter`: `ScriptWidgetModel.refresh()` returns early while a refresh is
  running, so a hook finishing during a timer refresh doesn't refresh again (stale until the next
  interval). Rare; a "rerun requested" flag would fix it.
- Web extension dock items (not widgets) with `"onDrop": true` are highlighted as drop targets, but
  have no event sink, so the drop is ignored.
- `SimpleExtension.handleTap` is empty, unlike the protocol default (which calls
  `performDockItemAction` for dock items). No effect today: SimpleExtension can't provide dock items.
