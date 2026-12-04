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
