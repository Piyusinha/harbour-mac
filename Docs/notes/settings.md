# Settings, edit mode, gallery and onboarding (worker 5)

## What's here
- `HarborCore/Features/Settings` (pure, tested on Linux — `Tests/HarborCoreTests/Settings*Tests.swift`):
  - `PresetDocument` / `PresetDocumentCodec`: `.harborpreset` JSON (format version, newer-format error,
    2 MB / 200-items-per-shelf caps, fresh UUIDs on import, layout passed through `DockEditor.normalized`,
    appearance clamped). `SettingsArchive`: whole-settings backup with migration + repair of stale ids.
  - `SettingsPane` + `SettingsSearchIndex`: ranked sidebar search over a catalog of every setting.
  - `SpaceHelpers` (unique names, symbol suggestions, summaries), `DisplayAssignmentResolver`,
    `PermissionExplainer` (copy + System Settings deep links), `SystemDockImporter` (reads
    `com.apple.dock` `persistent-apps` so first run can start from the user's Dock), `WidgetDragPayload`.
- `HarborUI/Settings`: `SettingsRootView` (NavigationSplitView, `.searchable(placement: .sidebar)`), panes
  Appearance (mini dock preview), Layout, Behaviour (+ per-display Space pickers), Spaces, Presets,
  Extensions (embeds `ExtensionsSettingsView`), Permissions, Accessibility, About. `PresetFilePanels`.
- `HarborUI/EditMode`: `EditModeToolbar`, `WidgetStylePopover`, `EditModeActions` (NSOpenPanel flows).
- `HarborUI/Gallery`: `WidgetGallerySheet` + `WidgetGalleryModel`.
- `HarborUI/Onboarding`: `OnboardingView` (4 steps: welcome/preset + import current Dock apps, look,
  permissions, hide system Dock with safety note).

## Research (inspiration only)
- DockDoor (GPL-3, /tmp/ref/DockDoor): `Views/Settings/Search/*` — a catalog of searchable items with
  keywords per tab/section. Harbor's `SettingsSearchIndex` uses the same idea, written from scratch with
  word-prefix scoring.
- Ice (GPL-3, jordanbaird/Ice): `Settings/SettingsView.swift` — NavigationSplitView + sidebar List with a
  selection enum, detail switch. Same structure here.
- The approved canvas boards `Settings.dc.html`, `EditMode.dc.html`, `FirstRun.dc.html` for copy, order
  and layout (glass pill toolbar, gallery with sidebar + light/dark previews, style pop-over, 3-step setup).

## Decisions
- All writes go through `DockStore` (`bindAppearance/bindBehaviour/bindLayout` helpers in
  `SettingsBindings.swift`). Layout flags use `DockEditor.replace` so they are undoable.
- Picking a tint swatch also switches the material to Tinted (matches the design).
- Per-instance widget settings: the style pop-over renders the extension's manifest `settings` fields and
  stores values in `WidgetInstance.configuration`; `WidgetContext.configuration(_:)` falls back to the
  extension-wide value.
- Importing a preset appends a Space via `store.replaceSettings` (DockStore has no "add this DockSpace"
  API) — this clears undo history. Suggest adding `DockStore.addSpace(_ space: DockSpace)`.
- "Increase contrast" is `DockAppearance.increaseContrast` (darker rim, stronger dividers/indicators, full-strength
  glass); "Reduce transparency" is `reduceTransparency` (opaque slab). Both live in Accessibility. Files written
  before the split had only `reduceTransparency` (set by the old "Increase contrast" switch);
  `SettingsMigrator.fillLegacyFields` turns `increaseContrast` on for them, without a schema bump.

## Untested / risks (no macOS compiler here — syntax-checked only)
- Depends on `ExtensionRegistry.widgetCatalog`, `.records[].manifest`, `.widgetView(for:render:)`,
  `WidgetCatalogEntry.extensionID/.extensionName/.contribution`, `ExtensionsSettingsView(registry:)`, and
  `IconProvider.shared.icon(for:size:)` exactly as in Docs/CONTRACTS.md.
- `EditModeToolbar` presents the gallery with `.sheet`. If the toolbar lives in a non-activating NSPanel the
  sheet may not get key focus (search field). Fix: host `WidgetGallerySheet` in its own NSWindow/NSPanel
  that can become key, passing a Binding that closes it.
- `.onMove` on Spaces inside a grouped `Form` may not show drag handles on macOS; the context menu has
  Move Up/Down as a fallback.
- Dragging a gallery preview into the dock needs the dock (worker 4) to accept `NSString` drops starting
  with `harbor-widget:` and decode them with `WidgetDragPayload(string:)`.
- `CFPreferencesCopyAppValue("persistent-apps", "com.apple.dock")` requires a non-sandboxed app (Harbor is).

## Review B

Fixed:
- About pane's Developer mode toggle now sets `ExtensionRegistry.developerMode` (which drives folder
  watching and calls back into `store.setDeveloperMode`); before, it only changed the store setting.
- Edit-mode "Add Divider" inserted beside the existing divider and was collapsed by normalization; it now
  inserts before Trash.
- MiniDockPreview geometry is explicitly `CGFloat`.

Remaining risks:
- Gallery opens as a `.sheet` from a non-activating panel; its search field may not take focus.
- `DockStore.canUndo`/`canRedo` are not `@Published`, so toolbar buttons may not refresh promptly.
- Dock still needs to accept `harbor-widget:` drag payloads from the gallery.

## Design fidelity

Compared against the canvas boards `EditMode.dc.html`, `Settings.dc.html` and `FirstRun.dc.html`
(canvas 66675ca0). Status: **fixed** in this pass, **kept** (deliberate extra or richer than the
design), **left** (needs model, app-shell or another worker's code).

### Edit mode toolbar
- Title copy is "Editing dock · Home space"; code said "Editing dock · Home". **fixed** (`EditModeCopy.title`).
- "Reset to preset" is a top-level pill button in the design; code hid it in the Presets menu. **fixed**
  (shown when the Space came from a preset).
- Extra Add / Rows / Undo / Presets / Spaces controls are not in the design. **kept** (needed to edit
  without a mouse; they sit between title and Done like the design's single row).

### Widget gallery
- Sidebar rows have a coloured 24 pt chip per widget; code used plain SF Symbols. **fixed** (`WidgetChipPalette`).
- Built-in widgets have no section header; extension widgets sit under one "FROM EXTENSIONS" header.
  Code used a "Widgets" header and one "From <ext>" section per extension. **fixed**.
- Hint copy is "or drag the preview into either row" (two rows); code said "into the dock". **fixed**
  (`EditModeCopy.dragHint`, "into the dock" in one-row mode).
- Empty search state ("No widgets match …") and empty catalog state exist in code; the design shows none. **kept**.

### Widget style pop-over
- Accent row shows five swatches (blue, green, orange, pink, purple); code showed the first six dock
  tints in another order. **fixed** (`SettingsSwatches.widgetAccents`; "default" button kept).
- Remove is a full-width, red-tinted rounded button. **fixed** (tinted bordered style).
- Material segment has four options (Auto/Light/Dark/Glass); code adds Colour. **kept** (model supports it).
- "Refresh every 2 seconds" row comes from the System Stats manifest settings. **left** (widget worker).

### Settings window
- Sidebar order is Appearance, Layout, Behaviour, Spaces, Extensions; code put Presets before
  Extensions. **fixed** (Presets, Permissions, Accessibility, About follow).
- Sidebar card reads "Version 0.3 · Up to date". **left** (no update checker; shows version only).
- Appearance › Dock: tint swatches in design order Blue, Indigo, Purple, Pink, Orange, Yellow, Green,
  Teal. **fixed**. "Follow system appearance (Light by day, Dark at night)". **fixed** (`followSystemAppearance`; see below).
- Appearance: "Reduce transparency" duplicated Accessibility › Increase contrast (same field). **fixed**
  (lives in Accessibility only).
- Appearance › Icons and widgets: "Widgets match the dock material" toggle. **fixed**
  (`WidgetMaterialMatch`; the widget style picker shows only when it is off). "Icon style
  (Default/Tinted/Clear)" and "Corner style: Concentric". **fixed** (`iconStyle`, `cornerStyle`).
- Layout › Size: Icon size slider, Magnification toggle and Magnification amount slider live in Layout,
  not Appearance. **fixed** (`MagnificationControl` maps the slider to the three levels).
- Layout › Details: "Show indicators for open apps" toggle. **fixed** (`IndicatorControl`; indicator
  style picker shown when on). "Widget row height 1.2 × icon size". **fixed** (`widgetRowHeight`, pop-up of 1.0–1.5 ×; disabled in one-row mode).
- Behaviour › System Dock footer "Under the hood: defaults write com.apple.dock autohide …". **fixed**.
- Behaviour › Harbor: auto-hide titled "Automatically hide and show Harbor". **fixed** (picker kept: richer).
  "Minimise windows into their app icon". **fixed** (`minimizeIntoIcon`). "Show or hide Harbor ⌥ ⌘ D".
  **left** (no global hotkey in the app shell).
- Spaces › Switching section with per-display Space rows. **fixed** (shows `DisplayAssignmentList` when
  docks are per display). "Switch Space with macOS Focus". **left** (no Focus integration).
- Extensions: Installed list with status pills and a Developer section with folder path is
  `ExtensionsSettingsView` (extensions worker); it already matches. **kept**.

### Onboarding (FirstRun board)
- Three steps (welcome + preset, permissions, hide system Dock); code had four with a separate "look"
  step. **fixed** (look step removed; the preset sets the look).
- Welcome copy "We copied the apps from your current Dock. Pick a starting look…" and a 2-column preset
  grid. **fixed**.
- Permissions list is Accessibility, Music and Spotify, Location, Calendars, each with "Needed now / Asked
  when you add …" copy; code listed Screen Recording too and used the long Settings copy. **fixed**
  (`OnboardingPermissions`).
- Step 3 copy: "Restore it any time from the menu bar… comes back within seconds". Code said "the next
  time Harbor starts", which undersold `CrashWatchdog` (it restores at once). **fixed**; the design's
  ⌥ ⌘ ⇧ D shortcut is **left** (no hotkey exists, so the copy does not mention it).

### Safety net, accessibility, empty states
- Crash notification ("Harbor quit unexpectedly", Reopen / Send report), safe mode after three crashes,
  and menu items "Restore system Dock" / "Start in safe mode". **left** (app shell, out of scope).
- Accessibility pane subtitle "Harbor follows the system settings automatically; nothing extra to turn
  on." **fixed**. Keyboard focus (Ctrl-F3, arrows, Return) is **left**: not implemented in the dock, so
  Settings does not advertise it.
- Widget empty/permission tiles ("Nothing playing", "Location is off" …) belong to the widgets. **left**.

### Edit-mode wiggle
- The Dock board tilts items a fixed −1.3° / +1.3° alternating per index (`transition: transform 0.2s`); code
  rocked them continuously through ±1.3°. **fixed**: `DockIconDecorationMetrics.wiggleTilt(index:)` is the
  resting tilt, eased in over 0.2 s; unless Reduce Motion is on it "breathes" by ±0.35° (1.6 s period,
  neighbours out of phase, never crossing zero) via `wiggleAngle(index:time:animated:)`. Under Reduce Motion
  the static tilt stays (it does not move).

## Settings model compatibility and new fields

Decoding: `DockAppearance`, `DockBehaviour`, `DockLayout`, `DockSpace`, `HarborSettings`, `ExtensionUserState`,
`WidgetInstance`, `WidgetStyle`, `FileStack` and `AppFolder` have hand-written `init(from:)` with
`decodeIfPresent` and the memberwise defaults; encoding stays synthesized (same keys). So adding a field never
breaks an older settings file, and a newer file's unknown keys are ignored by older builds (the schema version
was **not** bumped, so older builds don't refuse new files). Identity fields stay required:
`WidgetInstance.extensionID`/`kind`, `FileStack.path`. Extras: a `HarborSettings` with no Spaces gets the
Everyday Space; a missing or stale `activeSpaceID` points at the first Space; `DockSpace` without `id`/`name`
gets a fresh UUID / "Space"; `FileStack` without `name` uses the folder name; `AppFolder` without `name` is
"Folder". Tests: `CoreSettingsCompatibilityTests`.

New fields (all wired end to end):

| Field | Default | Settings | Rendering |
|---|---|---|---|
| `DockAppearance.followSystemAppearance` | off | Appearance › Dock toggle (note when the material is Clear/Tinted) | `SystemAppearanceObserver` (HarborApp: KVO on `NSApp.effectiveAppearance` + `AppleInterfaceThemeChangedNotification`) → `DockStore.setSystemIsDark` → `effectiveAppearance(forDisplay:)` swaps Light↔Dark for drawing only; Settings still edits the stored material |
| `iconStyle` (`default`/`tinted`/`clear`) | default | Appearance › Icons and widgets, segmented | `dockIconStyle(_:tint:isDark:)` (HarborDesign) on app, folder, stack and Trash tiles and the mini preview: Tinted = desaturated × dock tint, Clear = desaturated, 72 % opacity. An approximation; macOS gives third-party apps no access to the system's tinted/clear icon variants |
| `cornerStyle` (`concentric`/`uniform`/`compact`) | concentric | Appearance › Icons and widgets, pop-up | `DockGeometry.Metrics.cornerRadius`: widget radius + padding / widget radius / 16 % of icon size |
| `widgetRowHeight` | 1.2 (1.0–1.6) | Layout › Arrangement, pop-up "1.2 × icon size" | `Metrics.widgetUnit` (two-row docks), panel size in `DockWindowController`, mini preview |
| `increaseContrast` | off | Accessibility (separate from Reduce transparency) | `MaterialPalette.withIncreasedContrast()` and `GlassBackground(increaseContrast:)`; the system's Increase Contrast (`colorSchemeContrast`) does the same |
| `DockBehaviour.minimizeIntoIcon` | on | Behaviour › Harbor | Clicking a running app whose windows are all minimised restores one (`MinimizeIntoIcon.windowToRestore`). Harbor never shows minimised windows as separate tiles; it does not write the system Dock's `minimize-to-application` key (that belongs to `SystemDockController`, which restores only what it saved) |

Untested on macOS: the observer's timing when Auto switches at sunset, `colorMultiply` on icon images (may look
flat on some icons), and whether `Picker` with `Double` tags shows the right selection in grouped forms.

## Review O

Compile review (read as the Swift 5-mode compiler for Xcode 26 / macOS 14) of Settings, EditMode, Gallery
and Onboarding after the design-fidelity and new-settings changes. No source changes were needed.

Verified against the declarations:
- New model fields: `DockAppearance.iconStyle` (`DockIconStyle`, `.standard` = "default"), `cornerStyle`
  (`DockCornerStyle`), `widgetRowHeight` (`Double`), `increaseContrast`, `followSystemAppearance` and
  `DockBehaviour.minimizeIntoIcon` are all non-optional, so the `bindAppearance`/`bindBehaviour` key paths,
  segmented/pop-up `Picker` tags and `Toggle(isOn:)` bindings match. The widget-row-height `Picker` binds a
  `Binding<Double>` with `Double` tags from `WidgetRowHeightControl.options`.
- HarborDesign: `GlassBackground(material:tint:opacity:cornerRadius:reduceTransparency:showsShadow:increaseContrast:)`
  (labels in order, defaults skipped), `dockIconStyle(_:tint:isDark:)`, `WidgetToneBackground(tone:accent:cornerRadius:)`,
  `SquircleShape()`. `DockGeometry.Metrics(appearance:rowMode:)` and its `cornerRadius`/`widgetUnit` are `Double`
  and converted to `CGFloat` at every use.
- Sliders all bind `Binding<Double>` with `ClosedRange<Double>` and `Double` steps; no `CGFloat` bindings.
- Only Optional `Picker` selection is `DisplayAssignmentList` (`UUID?`), and its tags are `UUID?.none` /
  `UUID?.some(id)`. `List(selection:)` uses `SettingsPane?` and `String?` with non-optional tags (allowed for List).
- `.onChange` uses the two-parameter form; `.alert`/`.confirmationDialog` use `actions:`/`message:` builders.
- DockStore (`@MainActor`), ExtensionRegistry (`@MainActor`; `records`, `widgetCatalog`, `developerMode`,
  `widgetView(for:render:)`), `WidgetRenderInfo(size:metrics:tone:accent:isEditing:isPlaceholder:reduceMotion:)`,
  `WidgetDragPayload`, `PresetDocument`/`PresetDocumentCodec`/`SettingsArchive`, `SystemDockImporter`,
  `JSONFileSettingsStore.defaultDirectory()`, `PermissionsProviding.request(_:) async`, `restoreOriginalState() throws`:
  names, labels and throws/async all match. NSOpenPanel/NSSavePanel files import `UniformTypeIdentifiers`.
- No type in these folders collides with SwiftUI or with another module's public type (the HarborExtensionHost
  `StatusPill` is internal). Spot-checked on Linux with `swiftc -typecheck`: `switch` on `RGBAColor` static
  members, two-parameter closures over `enumerated()` element tuples, and a discardable `@discardableResult`
  call as a `() -> Void` single-expression closure.

Expected warnings only (not errors): `.menuStyle(.borderlessButton)` deprecation in `PresetCard`, and
Sendable diagnostics for `PermissionsModel.request` passing a non-Sendable `PermissionsProviding` into an
async call.
