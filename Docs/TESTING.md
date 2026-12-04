# Harbor manual test plan (first morning on a Mac)

Harbor has never run on macOS. This plan walks through everything once, in an order where each step only
depends on earlier ones. Every step gives the **action**, the **expected result**, and **where the code lives**
if it fails. Paths are relative to the repository root; `Core/` means `Sources/HarborCore/`.

Tips before you start
- Keep a Terminal open with the log stream: `log stream --predicate 'subsystem == "app.harbor"' --level debug`.
- Write down your system Dock settings first: `defaults read com.apple.dock autohide; defaults read com.apple.dock autohide-delay`.
  If anything goes wrong: `defaults delete com.apple.dock autohide-delay; killall Dock` brings the Dock back.
- Harbor's files: `~/Library/Application Support/Harbor/` (`settings.json`, `settings.json.bak`, `Extensions/`,
  `claude.sock`, crash markers). Deleting the folder resets Harbor to first launch.
- Mark each step ✓ / ✗ and paste errors next to it; most first-build failures are listed in README → Known issues.

---

## 1. Build

| # | Action | Expected | If it fails |
|---|---|---|---|
| 1.1 | `xcode-select -p`, `swift --version` | Xcode 26 / Swift 6.2 (older Xcode works without Liquid Glass) | Install Xcode 26, `sudo xcode-select -s /Applications/Xcode.app` |
| 1.2 | `swift test` | HarborCore tests all pass (same count as on Linux) | `Tests/HarborCoreTests/`; macOS-only differences are usually Foundation formatting or `JSONSerialization` number/bool bridging |
| 1.3 | `swift build` | Builds all modules. Expect a first round of compile errors in AppKit/SwiftUI code | README → "Known issues" lists the likely spots (Liquid Glass spelling in `Sources/HarborDesign/GlassBackground.swift`, `DockRootView.scene(size:)` type-check time, EventKit/CoreLocation enum cases, AX CF casts in `Sources/HarborPlatform/Accessibility/AXElement.swift`) |
| 1.4 | `scripts/build-app.sh` | `dist/Harbor.app`, ad-hoc signed, `Info.plist` and entitlements copied | `scripts/build-app.sh`, `Sources/HarborApp/Info.plist`, `Sources/HarborApp/Harbor.entitlements` |
| 1.5 | `open Package.swift`, pick the **Harbor** scheme, Run | Harbor launches from Xcode (menu bar icon appears). Notifications and launch at login need the `.app` from 1.4 | `Package.swift` (product/target names), `Sources/HarborApp/HarborMain.swift` |
| 1.6 | Optional: `brew install xcodegen && xcodegen && open Harbor.xcodeproj`, set your team, Run | Signed build, so permissions stick between builds | `project.yml` |

Use the signed build (1.6, or `SIGN_IDENTITY="Apple Development: …" scripts/build-app.sh`) for the permission
steps; ad-hoc builds are treated as a new app each time and macOS asks again.

## 2. First launch and onboarding

| # | Action | Expected | If it fails |
|---|---|---|---|
| 2.1 | `rm -rf ~/Library/Application\ Support/Harbor`, then `OPEN=1 scripts/build-app.sh` | Menu bar icon, the dock appears at the bottom, onboarding window opens: "Welcome to Harbor" | `Sources/HarborApp/AppDelegate.swift` (launch order), `Sources/HarborApp/AuxiliaryWindows.swift` (`showOnboarding`) |
| 2.2 | Welcome: pick a preset and a look, Continue | Dock behind the window updates live to the preset/material | `Sources/HarborUI/Onboarding/OnboardingView.swift`, `Core/Model/Preset.swift` |
| 2.3 | "What Harbor needs": press **Allow** on each row | Each row triggers its system prompt or opens the right System Settings pane; rows turn green once granted (return to the window) | `Sources/HarborPlatform/System/PermissionsService.swift`, `Core/Features/Platform/SystemSettingsLinks.swift` |
| 2.4 | "Hide the system Dock": leave it on, **Start using Harbor** | System Dock slides away within a second; `defaults read com.apple.dock autohide-delay` prints 1000 | `Sources/HarborPlatform/System/SystemDockController.swift`, `Core/Features/Platform/SystemDockDefaults.swift` |
| 2.5 | Quit (menu bar → **Quit Harbor and Restore Dock**) and relaunch | Onboarding does not appear again; layout and look are as you left them | `Core/Persistence/SettingsStore.swift` (`hasCompletedOnboarding`), `settings.json` |

## 3. System Dock hide/restore and crash recovery

| # | Action | Expected | If it fails |
|---|---|---|---|
| 3.1 | Menu bar → Quit Harbor and Restore Dock | System Dock comes back with your original `autohide`/`autohide-delay` (compare with the values you wrote down) | `SystemDockController.restoreOriginalState()`, `AppDelegate.shutdown()` |
| 3.2 | Relaunch, then `kill -9 $(pgrep -x Harbor)` | Within ~2 s the system Dock reappears (watchdog removed the long delay) | `Sources/HarborApp/CrashWatchdog.swift` (detached shell guardian) |
| 3.3 | Launch Harbor again | Your exact original Dock settings are restored then re-hidden; no duplicate snapshot | `SystemDockController.restoreIfNeededAfterCrash()` |
| 3.4 | `kill -9` twice in a row (relaunching in between, each run under 2 minutes), then launch | Starts in **Safe Mode** (menu bar menu and Settings › Extensions show the banner) | `Core/Features/Extensions/SafeModePolicy.swift`, `CrashWatchdog.recordLaunch()` |
| 3.5 | Settings › Behaviour → turn off "Hide the system Dock" | System Dock returns while Harbor keeps running; turning it on hides it again | `Sources/HarborUI/Settings/BehaviourSettingsPane.swift`, `SystemDockController` |
| 3.6 | Log out and back in with Harbor running | System Dock is restored on logout (quit path), hidden again when Harbor starts | `AppDelegate.applicationWillTerminate` |

## 4. Dock features

| # | Action | Expected | If it fails |
|---|---|---|---|
| 4.1 | Look at the dock | Glass slab (Liquid Glass on macOS 26, blur on 14/15), real app icons, Finder first, Trash last, dividers | `Sources/HarborUI/Dock/DockRootView.swift`, `Sources/HarborDesign/GlassBackground.swift`, `Sources/HarborPlatform/Apps/IconProvider.swift` |
| 4.2 | Move the pointer along the icons | Smooth magnification (cosine falloff), widgets never magnify; pointer leaving resets | `Core/Layout/Magnification.swift`, `Sources/HarborUI/Dock/DockInteractionModel.swift` |
| 4.3 | Do 4.2 while another app is frontmost | Hover and magnification still work (non-activating panel) | `Sources/HarborApp/DockPanel.swift`, `DockWindowController.updatePointer()` |
| 4.4 | Click outside the dock slab, just above it | The click reaches the window underneath (click-through) | `DockWindowController` interactive regions |
| 4.5 | Click a pinned app that isn't running | Launch bounce, then running indicator (dot/line/glow per Settings › Layout) | `Core/Features/Dock/BounceAnimation.swift`, `Sources/HarborPlatform/Apps/WorkspaceAppController.swift` |
| 4.6 | Open an app that isn't pinned | It appears after the pinned apps; quitting removes it | `Sources/HarborPlatform/Apps/WorkspaceRunningAppsService.swift`, `Core/Layout/DockLayoutEngine.swift` |
| 4.7 | Hover an icon | Name label above it | `Sources/HarborUI/Dock/DockTiles.swift` |
| 4.8 | Get a Mail/Messages badge | Same badge as the hidden system Dock (needs Accessibility) | `Sources/HarborPlatform/Accessibility/DockBadgeService.swift`, `Core/Features/Platform/DockTileParsing.swift` |
| 4.9 | Right-click an app | Menu: Keep in Dock, Show in Finder, New Window ⌘N, Hide ⌘H, Quit ⌘Q, Force Quit ⌥⌘⎋, window list | `Sources/HarborUI/Dock/DockPopups.swift`, `Core/Features/Platform/NewWindowMenu.swift` |
| 4.10 | Right-click Safari → New Window | A new Safari window (presses its menu item via Accessibility) | `WorkspaceAppController` + `NewWindowMenu` |
| 4.11 | Hover a running app with windows | Window previews (ScreenCaptureKit thumbnails); focus, minimise, close buttons work | `Sources/HarborUI/Dock/WindowPreviewPopup.swift`, `Sources/HarborPlatform/Windows/WindowService.swift`, `Core/Features/Platform/WindowFiltering.swift` |
| 4.12 | Minimise a window (⌘M) with "Minimise windows into their app icon" off | A small card appears before the Trash; click restores the window | `Core/Features/Dock/MinimizedWindows.swift`, `MinimizeIntoIcon.swift` |
| 4.13 | Drag an app from Finder/Applications onto the dock | It is pinned at the drop position | `Sources/HarborUI/Dock/DockDropSupport.swift` |
| 4.14 | Drop a file on an app icon | The app opens the file | `DockDropSupport.swift` |
| 4.15 | Click the Downloads stack | Fan/grid/list pop-up, sorted per the stack's options; clicking a file opens it | `Sources/HarborPlatform/Files/FileStackService.swift`, `Core/Features/Platform/FileStackSorter.swift` |
| 4.16 | Click an app folder | Grid pop-up of its apps | `DockPopups.swift` |
| 4.17 | Drag a file onto the Trash; right-click Trash → Empty Trash | File moves to the Trash, icon turns full; Empty asks Finder (Automation prompt) and turns empty | `Sources/HarborPlatform/Files/TrashService.swift` |
| 4.18 | Start an extension that sets a progress ring or status pill (see 10.2 / 10.3) | Ring around the icon; pill above it, hugging its text | `Core/Model/AppStatus.swift`, `DockTiles.swift` |
| 4.19 | Press ⌥⌘D, then ⌥⇧⌘D | Harbor hides/shows; edit mode toggles. If ⌥⌘D does nothing, the system shortcut owns it (README) | `Sources/HarborApp/GlobalHotKeyController.swift`, `Sources/HarborPlatform/System/CarbonHotKeyService.swift` |
| 4.20 | Settings › Behaviour → each auto-hide mode (never, always, when overlapped, full screen) | Dock hides/reveals at the edge as described; a maximised window triggers "when overlapped" | `Core/Features/Dock/AutoHideController.swift`, `DockWindowController.evaluateAutoHide()` |
| 4.21 | Settings › Layout → position Left, Right, Bottom | Dock moves to the edge, pop-ups open inward | `Core/Features/Dock/DockGeometry.swift`, `DockSceneLayout.swift` |
| 4.22 | Settings › Layout → Rows: two | Apps on top, widgets below | `Core/Layout/DockLayoutEngine.swift` |
| 4.23 | VoiceOver (⌘F5) over the dock | Each icon/widget is announced with actions (full checks: section 13) | `DockRootView.swift` item accessibility, `Core/Features/Accessibility/DockAccessibility.swift` |
| 4.24 | Appearance → Material Tinted, turn on **Match wallpaper colour**; change the desktop picture; switch Spaces with different pictures | The glass takes the wallpaper's colour within a second of a Space switch, or within 3 minutes after a picture change; a black or white picture keeps your tint | `Core/Features/Dock/WallpaperTint.swift`, `Sources/HarborPlatform/Displays/WallpaperSampler.swift`, `Sources/HarborApp/WallpaperTintObserver.swift` |

## 5. Widgets

Add each from the gallery (section 7). For each: try **S, M and L** (widget style pop-over: right-click → Edit Widget…)
and each tone **Light, Dark, Glass, Colourful**. Check text fits, corners are concentric with the dock, and the
placeholder → loading → ready sequence shows no flashing.

| # | Widget | Expected | If it fails |
|---|---|---|---|
| 5.1 | Clock (analog) | Smooth second hand, correct time | `Sources/HarborWidgets/Clock/ClockWidgets.swift`, `Core/Features/Widgets/ClockMath.swift` |
| 5.2 | Digital Clock, World Clock settings | Correct time zones | same |
| 5.3 | Now Playing | Play something in Music, then Spotify: title, artist, artwork, play/pause/skip work. With `brew install media-control` it updates instantly; otherwise every 2 s (Automation prompt) | `Sources/HarborPlatform/Media/NowPlayingService.swift`, `Core/Features/Widgets/MediaControlParser.swift`, `Sources/HarborWidgets/Music/NowPlayingWidget.swift` |
| 5.4 | Calendar | Date; next event after granting Calendars | `Sources/HarborPlatform/Calendar/EventKitCalendarService.swift`, `Core/Features/Widgets/CalendarTileModel.swift` |
| 5.5 | Weather | Location prompt, then current weather (Open-Meteo); a city in the widget settings works without Location | `Sources/HarborPlatform/Weather/WeatherService.swift`, `Core/Features/Widgets/OpenMeteo.swift` |
| 5.6 | System Stats | CPU, memory, disk, network, battery move; temperature shows a value or "—" | `Sources/HarborPlatform/Stats/SystemStatsService.swift`, `SMCReader.swift`, `Core/Features/Widgets/SystemMetrics.swift` |
| 5.7 | Focus Timer | Start/pause/reset; notification at the end (app build only) | `Sources/HarborWidgets/Focus/FocusTimerWidget.swift`, `Core/Features/Widgets/FocusTimer.swift` |
| 5.8 | Pixel Pet "Pinch" | Animates, reacts to clicks, mood changes over time | `Sources/HarborWidgets/Pet/PixelPetWidget.swift`, `Core/Features/Widgets/PixelPet.swift` |
| 5.9 | GIF/image tile | Pick a GIF: animates edge to edge; still images work | `Sources/HarborWidgets/GIF/GIFWidget.swift` |
| 5.10 | Turn on Reduce Motion (Settings › Accessibility) | Clock second hand ticks, pet and bounces calm down | `Core/Features/Widgets/WidgetDesign.swift`, `BehaviourSettingsPane`/`AccessibilitySettingsPane.swift` |

## 6. Edit mode

| # | Action | Expected | If it fails |
|---|---|---|---|
| 6.1 | Right-click empty dock space → Edit Dock… (or ⌥⇧⌘D, or menu bar → Edit Dock) | Icons wiggle, remove (−) badges, edit toolbar above the dock | `Sources/HarborUI/EditMode/EditModeToolbar.swift`, `EditModeActions.swift` |
| 6.2 | Drag an icon to a new position; drag a widget | Reorders with live gap; widgets stay in the widget shelf | `Core/Editing/DockEditor.swift` (invariants) |
| 6.3 | Remove an item, then Undo and Redo (toolbar or ⌘Z/⇧⌘Z) | Item returns/disappears | `DockEditor` undo stack, `DockStore.undo/redo` |
| 6.4 | Toolbar: add app, folder, stack, divider | Each appears and persists after relaunch | `EditModeActions.swift`, `Core/Model/DockItem.swift` |
| 6.5 | Right-click a widget → Edit Widget… | Pop-over with size and tone; changes apply live. If it can't take keyboard focus see README | `Sources/HarborUI/EditMode/WidgetStylePopover.swift` |
| 6.6 | Done | Wiggle stops, layout saved (`settings.json` updated within ~1 s) | `DockStore` save debounce |

## 7. Widget gallery

| # | Action | Expected | If it fails |
|---|---|---|---|
| 7.1 | Edit toolbar → Add Widget (or right-click the dock / menu bar → Add Widget…) | Gallery with live previews of every built-in and extension widget, size picker | `Sources/HarborUI/Gallery/WidgetGallerySheet.swift`, `WidgetGalleryModel.swift` |
| 7.2 | Click Add, and drag a card onto the dock | Widget appears where dropped (drop on empty space, not on an icon) | `WidgetGallerySheet`, `DockDropSupport.swift` |
| 7.3 | Search the gallery | Filters by name/extension | `WidgetGalleryModel.swift` |

## 8. Settings panes

Open Settings (menu bar → Settings…, ⌘,). Check every control changes the dock live and survives a relaunch.

| # | Pane | Check | Code |
|---|---|---|---|
| 8.1 | Appearance | Material (Light/Dark/Clear/Tinted), tint swatches and custom colour (switch to Tinted), Match wallpaper colour, glass opacity, follow system appearance (toggle Dark Mode), icon style, widget style, corner style, names, badges | `Sources/HarborUI/Settings/AppearanceSettingsPane.swift`, `Core/Model/Appearance.swift` |
| 8.2 | Layout | Rows, position, widget row height, icon size, magnification, dividers, indicators, running/recent apps | `LayoutSettingsPane.swift` |
| 8.3 | Behaviour | Hide system Dock, auto-hide, click action, minimise into icon, bounces, open at login (app build; check System Settings › General › Login Items), all desktops, above full screen, previews, keyboard shortcuts (conflict message), multiple displays | `BehaviourSettingsPane.swift`, `Sources/HarborPlatform/System/LaunchAtLoginService.swift` |
| 8.4 | Spaces | See section 9 | `SpacesSettingsPane.swift` |
| 8.5 | Presets | Apply each of the six presets; export a `.harborpreset`, re-import it; settings export/import | `PresetsSettingsPane.swift`, `PresetFilePanels.swift`, `Core/Features/Settings/PresetDocument.swift` |
| 8.6 | Extensions | See section 11 | `Sources/HarborExtensionHost/Views/ExtensionsSettingsView.swift` |
| 8.7 | Permissions | Each row shows the real state and its button opens the right System Settings pane | `PermissionsSettingsPane.swift`, `PermissionsService.swift` |
| 8.8 | Accessibility | Reduce motion, reduce transparency (solid slab), increase contrast, names on hover | `AccessibilitySettingsPane.swift` |
| 8.9 | About | Version, links | `AboutSettingsPane.swift`, `Sources/HarborApp/AppInfo.swift` |
| 8.10 | Search field | "wallpaper", "bounce", "login" jump to the right pane and row | `Core/Features/Settings/SettingsSearchIndex.swift` |
| 8.11 | Corrupt `settings.json` (add junk), relaunch | Harbor loads `settings.json.bak` and says so; no crash | `Core/Persistence/SettingsStore.swift` |

## 9. Spaces, presets, multiple displays

| # | Action | Expected | If it fails |
|---|---|---|---|
| 9.1 | Settings › Spaces → new Space, give it its own look | Switching Spaces (menu bar → Dock Spaces) swaps layout and look | `SpacesSettingsPane.swift`, `Core/Features/Settings/SpaceHelpers.swift`, `Core/Model/DockSpace.swift` |
| 9.2 | Reset Harbor (delete its support folder) and go through onboarding again | The Welcome step lists your old Dock's apps and puts them in the dock | `Core/Features/Settings/SystemDockImporter.swift`, `OnboardingView.readSystemDockApps()` |
| 9.3 | Connect a second display; Behaviour › Docks: main only, mirrored, per display, follow pointer | Docks appear on the right screens; per display lets each screen pick a Space | `Sources/HarborApp/DockWindowManager.swift`, `Sources/HarborPlatform/Displays/ScreenDisplayService.swift`, `Core/Features/Dock/DockGeometry.swift` (`DisplayPlacement`) |
| 9.4 | Unplug the display | Its dock closes, no crash; the other stays | `DockWindowManager.reconcile()` |
| 9.5 | Different wallpapers per display with Match wallpaper colour on | Each dock tints from its own display | `WallpaperTintObserver`, `DockStore.wallpaperTints` |
| 9.6 | Full-screen app, swipe between macOS Spaces | Dock follows "Show on all desktops" / "Stay visible over full-screen apps" | `DockPanel.swift` collection behaviour |

## 10. Permission prompts

Run once with everything denied, then grant one by one. Nothing should crash or hang while denied.

| # | Permission | Trigger | Expected | Code |
|---|---|---|---|---|
| 10.1 | Accessibility | Onboarding Allow, or a badge/window preview | System prompt; afterwards badges, previews, New Window, minimised cards work | `PermissionsService.swift`, `AXElement.swift` |
| 10.2 | Screen Recording | Hover an app (previews) | Prompt (macOS may require a relaunch); thumbnails appear | `WindowService.swift` |
| 10.3 | Automation (Music, Spotify, Finder) | Now Playing without media-control; Empty Trash | One prompt per target app | `NowPlayingService.swift`, `TrashService.swift` |
| 10.4 | Calendars | Calendar widget | Prompt, then next event | `EventKitCalendarService.swift` |
| 10.5 | Location | Weather widget | Prompt, then local weather | `WeatherService.swift` |
| 10.6 | Notifications | Focus timer end, Claude "needs you" | Prompt on first notification (app build only) | `ExtensionRegistry.postNotification` |

## 11. Extensions

Copy examples into the Extensions folder (Settings › Extensions › **Open Extensions Folder**, or **Install from
Folder…**): `cp -R Examples/uptime ~/Library/Application\ Support/Harbor/Extensions/`.

| # | Action | Expected | If it fails |
|---|---|---|---|
| 11.1 | Install `uptime` | Row says **Needs permission**; Review… shows the permission sheet with "Run script" | `Sources/HarborExtensionHost/Views/PermissionSheet.swift`, `Core/Extensions/ManifestValidator.swift`, `Core/Extensions/ExtensionStatus.swift` |
| 11.2 | Allow, add the Uptime widget | S: value + ring, M: items, L: title row and bars; refreshes every 60 s. When load ≥ cores, a warning pill "Load …" appears above Activity Monitor (pin it) | `Sources/HarborExtensionHost/Runtimes/ScriptExtension.swift`, `ScriptRunner.swift`, `Views/ScriptWidgetView.swift`, `Core/Features/Extensions/ScriptOutputParser.swift` |
| 11.3 | Install `battery` (SwiftBar text) | Battery level, items from the body lines | same, `ScriptOutputParser.parseText` |
| 11.4 | Install `world-clock` (web) | Three cities, transparent background, follows tone. Turn on its setting "Show the first city's time above the Clock app" with Clock pinned: pill "Lisbon 09:41" | `Sources/HarborExtensionHost/Runtimes/WebExtension.swift` (bridge script, `WebBridgeMessage`) |
| 11.5 | Build and install `hello-native` (`Examples/hello-native/build.sh`, copy the folder) | Widget appears; if the bundle fails to load, the row shows Error with the reason | `Sources/HarborExtensionHost/Runtimes/NativeBundleLoader.swift`, Package.swift `-export_dynamic` |
| 11.6 | Turn an extension off and on; Uninstall | Widgets show "Disabled" placeholder, then return; uninstall removes the folder | `Sources/HarborExtensionHost/Registry/ExtensionRegistry.swift` |
| 11.7 | Developer mode on; edit `uptime.sh` and save | HUD "Reloaded Uptime in …"; DEV tag on the tile; Log panel shows stderr; Copy/Clear work | `Registry/FSEventsWatcher.swift`, `Sources/HarborApp/ExtensionToastController.swift`, `Views/ExtensionDiagnosticsViews.swift` |
| 11.8 | Web console: add `console.log("hi")` to world-clock | Line appears in the Log panel | `WebExtension` console bridge, `Registry/ExtensionDiagnostics.swift` |
| 11.9 | Developer mode off; make `uptime.sh` `sleep 20` and set `refreshInterval` to 5 | After three timeouts within 5 minutes: **Error**, "Stopped responding 3 times…", **Re-enable** works | `Core/Features/Extensions/ExtensionFailurePolicy.swift`, `ExtensionRegistry` |
| 11.10 | Hold ⇧ while launching Harbor | Safe Mode banner; folder extensions paused, built-ins work; **Restart Normally** resumes them without quitting | `SafeModePolicy.swift`, `ExtensionRegistry.enterSafeMode/exitSafeMode`, `StatusMenuController.swift` |
| 11.11 | Broken manifest (remove `version`) | Red **Error** pill with the validation message; nothing else breaks | `ManifestValidator.swift` |
| 11.12 | Web widget fetching a host not in `network` | Request blocked; with the host declared and granted it loads | `WebExtension.compileRules` |

## 12. Claude Code hooks plug-in

| # | Action | Expected | If it fails |
|---|---|---|---|
| 12.1 | Settings › Extensions › Claude Code Status → turn on, allow socket + notifications | `~/Library/Application Support/Harbor/claude.sock` exists, mode `srw-------` | `Sources/ClaudeStatusPlugin/UnixSocketServer.swift`, `ClaudeStatusExtension.swift` |
| 12.2 | **Save Hook Script**, **Copy Hooks JSON**, merge into `~/.claude/settings.json` | Script is executable; JSON is valid | `Examples/claude-hooks/`, `ClaudeStatusExtension` settings view |
| 12.3 | Run the "Test without Claude" command from `Examples/claude-hooks/README.md` | A "Needs you" session appears in the Claude Sessions widget, notification shown | `Core/Features/Extensions/ClaudeHookEvent.swift`, `ClaudeSessionsModel.swift` |
| 12.4 | Start a real Claude Code session, submit a prompt, approve a tool | Working → Needs you → Done; terminal badge shows the waiting count when that option is on | `ClaudeSessionsModel.swift`, `ClaudeViews.swift` |
| 12.5 | Quit Harbor, run Claude | Hook exits 0 instantly, Claude isn't slowed | `Examples/claude-hooks/harbor-hook.sh` |

## 13. Accessibility

Do this pass with VoiceOver on (⌘F5) unless a row says otherwise. Toggle the macOS switches in System Settings ›
Accessibility › Display; Harbor's own switches are in Settings › Accessibility. Background:
Docs/notes/dock.md → "Accessibility review".

| # | Action | Expected | If it fails |
|---|---|---|---|
| 13.1 | VoiceOver: move onto the dock (VO-arrows) | "Harbor Dock, toolbar", then items; each says its name, then its state ("Mail, running, 3 notifications"); no tooltip text is read | `DockRootView.itemView` modifiers, `DockItemSpokenDescription` |
| 13.2 | VO-⌘-Space on an app / Trash / widget | Actions menu: Show Windows, Hide, Quit, Keep in Dock / Empty Trash / Edit Widget | `DockRootView.itemActions` |
| 13.3 | VoiceOver on each widget (Clock, Now Playing, Calendar, Weather, Stats, Focus, Pet, GIF) at S, M and L | One element with the widget's name and its content as value (e.g. "Now Playing, Midnight City by M83, playing, 1 minute 23 seconds of 4 minutes 3 seconds"); buttons read separately with labels; VO-⌘-Space lists Play/Pause, Next track… on the summary | `Core/Features/Accessibility/WidgetAccessibility.swift`, the widget's view in `Sources/HarborWidgets` |
| 13.4 | Now Playing M/L: VoiceOver on "Playback position", VO-↑/↓ | Seeks ±10 s and the value updates | `NowPlayingWidget.progressBar` |
| 13.5 | Open a folder, a stack (list, grid and fan) and window previews; VoiceOver into them | Labelled pop-up ("Utilities folder"), title is a heading, items have names (files also size/age, Show in Finder action) | `DockPopups.swift`, `WindowPreviewPopup.swift` |
| 13.6 | VoiceOver off. With another app in front press ⌃F3 | That app stays active (its title bar stays lit); the frontmost app's icon in the dock gets a white+blue ring and its name label | `DockWindowController.focusFromKeyboard`, `DockRootView.beginKeyboardFocus` |
| 13.7 | Arrows, Return on a folder, arrows inside, Return | Focus moves along the dock (↑/↓ switch rows in two-row mode); Return opens the folder with the first app ringed; arrows move in the grid; Return opens the app | `DockRootView.handleKey`, `PopupKeyboard.swift`, `PopupKeyboardNavigation` |
| 13.8 | ⌃F3, open a folder, Escape, Escape | First Escape closes the pop-up and the ring returns to the folder icon; second gives the keyboard back to the app you were in | `DockRootView.popupChanged`, `handleEscape` |
| 13.9 | Mouse only: click a stack, press ↓ then Escape; then click a folder and click an app in it | Keys work without ⌃F3; Escape closes and you can type in your previous app straight away; opening an app from the folder leaves that app in front (no flash back to the old one) | `DockRootView.popupChanged`, `closePopupOpeningSomething`, `DockWindowController.endKeyboardFocus` |
| 13.10 | Edit mode from the right-click menu: ⌘Z, ⇧⌘Z, Escape | Undo/redo work and Escape leaves edit mode without ⌃F3; the previous app gets the keyboard back | `DockRootView.editingChanged`, `DockPanel.cancelOperation` |
| 13.11 | ⌃F3 in edit mode: ⌥-→, Delete | Item moves (VoiceOver announces "…, position 4 of 9"); Delete removes it and focus moves to the neighbour | `DockRootView.moveFromKeyboard`/`removeFromKeyboard` |
| 13.12 | Hover an app with windows after ⌃F3 opened previews (Show Windows action); ← →, ⌘W, Return | Cards ring in turn and show close/minimise; ⌘W closes, Return brings the window forward | `WindowPreviewPopup.swift` |
| 13.13 | Turn on Reduce Motion (macOS, then Harbor's switch with macOS off) | No magnification, bounce becomes a soft pulse, pop-ups fade, wiggle stops; clock second hand gone (minute updates); pet stands still in the middle; GIF shows its first frame with a play badge, a click plays it; gallery previews still | `HarborAccessibilityOptions`, `GIFWidget.swift`, `PixelPetWidget.swift`, `ClockWidgets.swift` |
| 13.14 | Turn on Increase Contrast, then Reduce Transparency | Tooltip solid with a border; slab solid; Glass widgets solid dark; status pills in Settings/Extensions gain an outline | `HarborPopover.swift`, `WidgetToneBackground.swift`, `HarborStatusPill.swift` |
| 13.15 | Contrast spot check: a white desktop picture, Glass widgets; then Light/Dark tones; Weather in daytime; Calendar | All widget text readable; red weekday and orange seconds visibly darker on Light, lighter on Dark; weather sky a deeper blue than the canvas | `WidgetToneLegibility`, `WidgetAccessibilityTests` (the maths) |
| 13.16 | Settings with VoiceOver: VO-U (rotor) → Headings in each pane; Permissions and Extensions panes | Pane titles are headings; status pills read "Status: Allowed"; buttons name their target ("Allow Calendars", "Show details for Uptime") | `SettingsComponents.swift`, `PermissionsSettingsPane.swift`, `ExtensionsSettingsView.swift` |
| 13.17 | Settings with the keyboard only (System Settings › Keyboard › Keyboard navigation on): Tab through Extensions | Every row's action and its "Show details" chevron are reachable; Return/Space activate them | `ExtensionsSettingsView.row` |
| 13.18 | Grayscale (Display › Color filters › Grayscale) in Settings › Permissions and Extensions | Each status is still clear from its symbol and word (check, triangle, octagon, minus, arrow) | `StatusPillStyle.symbolName` |
| 13.19 | Gallery (Add Widget) and onboarding with VoiceOver and keyboard | Gallery: search field labelled, size picker "Widget size", previews say name/size/tone with an Add to Dock action, Escape closes. Onboarding: step title is a heading, "Step 1 of 3", Allow buttons name the permission, Return continues, Escape goes back | `WidgetGallerySheet.swift`, `OnboardingView.swift` |

## 14. Wrap-up

- Quit Harbor from the menu bar: the system Dock must be exactly as before (`defaults read com.apple.dock`).
- Note CPU use in Activity Monitor while idle (target: well under 1 %), and with System Stats and Now Playing on.
- File every ✗ with the step number; most fixes land in the "If it fails" location.
