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
- "Increase contrast" maps to `DockAppearance.reduceTransparency` (no separate model field yet).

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
  Teal. **fixed**. "Follow system appearance (Light by day, Dark at night)". **left** (no model field).
- Appearance: "Reduce transparency" duplicated Accessibility › Increase contrast (same field). **fixed**
  (lives in Accessibility only).
- Appearance › Icons and widgets: "Widgets match the dock material" toggle. **fixed**
  (`WidgetMaterialMatch`; the widget style picker shows only when it is off). "Icon style
  (Default/Tinted/Clear)" and "Corner style: Concentric". **left** (no model fields).
- Layout › Size: Icon size slider, Magnification toggle and Magnification amount slider live in Layout,
  not Appearance. **fixed** (`MagnificationControl` maps the slider to the three levels).
- Layout › Details: "Show indicators for open apps" toggle. **fixed** (`IndicatorControl`; indicator
  style picker shown when on). "Widget row height 1.2 × icon size". **left** (no model field).
- Behaviour › System Dock footer "Under the hood: defaults write com.apple.dock autohide …". **fixed**.
- Behaviour › Harbor: auto-hide titled "Automatically hide and show Harbor". **fixed** (picker kept: richer).
  "Minimise windows into their app icon" and "Show or hide Harbor ⌥ ⌘ D". **left** (no model field / no
  global hotkey in the app shell).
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
