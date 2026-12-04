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
