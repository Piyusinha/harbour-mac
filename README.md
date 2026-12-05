# Harbor

A custom, deeply customizable Dock for macOS, built with SwiftUI and AppKit in Apple's
macOS 26 "Liquid Glass" design language. Apps, live widgets inside the dock, Dock Spaces,
presets, an edit mode with a widget gallery, and a plug-in system for new widgets and tools.

> **Status (morning of 2026-12-05): complete first version, never compiled on a Mac.**
> Written overnight in a Linux cloud container. `HarborCore` (the domain logic) compiles and its
> **455 unit tests pass** on Linux with Swift 6.0.3. The whole app (AppKit, SwiftUI,
> ScreenCaptureKit, EventKit, WebKit) **type-checks against hand-written SDK stand-ins**
> (`scripts/stub-typecheck.sh`), and was reviewed for compile errors, runtime bugs, design
> fidelity, performance, security and accessibility. The stand-ins are written from memory, so
> this is not a macOS build: expect a short round of compile fixes first.
>
> Where to look: [Docs/TESTING.md](Docs/TESTING.md) (morning test plan),
> [Docs/CODE_REVIEW.md](Docs/CODE_REVIEW.md), [Docs/notes/](Docs/notes) (decisions, sources and
> risks per area).

## Build and run

Requirements: macOS 14 or later (macOS 26 for Liquid Glass), Xcode 26 (Swift 6.2). Older Xcode
also works and uses the frosted-material fallback.

```bash
git clone https://github.com/Piyusinha/harbour-mac && cd harbour-mac
git checkout claude/project-thread-ovzw0d

# Option A: open the package in Xcode
open Package.swift            # pick the "Harbor" scheme, Run

# Option B: build a real Harbor.app (needed for permissions, notifications, launch at login)
scripts/build-app.sh          # → dist/Harbor.app (ad-hoc signed)
OPEN=1 scripts/build-app.sh   # build and launch

# Option C: an Xcode project via XcodeGen
brew install xcodegen && xcodegen && open Harbor.xcodeproj

# Tests
swift test                    # HarborCore tests (also run on Linux: scripts/linux-check.sh)
scripts/stub-typecheck.sh     # Linux only: type-check every module against SDK stand-ins (stubs/)
```

First time on a Mac? Follow the step-by-step manual test plan in [Docs/TESTING.md](Docs/TESTING.md).

On first launch Harbor shows onboarding (preset, look, permissions, hide the system Dock).
Everything is optional. **Quitting Harbor from the menu bar icon always restores the system
Dock**, and a crash watchdog restores it if Harbor dies.

Permissions Harbor may ask for, and why:

| Permission | Used for |
|---|---|
| Accessibility | badges read from the system Dock, window list, window previews, minimize/close, minimised-window cards, "New Window" |
| Screen Recording | window preview thumbnails |
| Automation (Music, Spotify, Finder) | Now Playing fallback, emptying the Trash |
| Calendars | Calendar widget |
| Location | Weather widget (or set a city in the widget's settings) |

Tip: with ad-hoc signing macOS treats each build as a new app and asks again. Use
`SIGN_IDENTITY="Apple Development: …" scripts/build-app.sh` or the XcodeGen project with your team.

## What's in it

**Dock**
- Liquid Glass dock (`glassEffect` on macOS 26, blur fallback) in Light, Dark, Clear and Tinted
  with any colour (or the wallpaper's colour, per display), glass opacity, icon size, magnification (off/small/medium/large, Dock-style
  cosine falloff), running indicators (dot/line/glow), hover labels, badges, launch and
  attention bounce, live progress rings, live status pills above icons set by extensions
  ("Exporting · 42 %", a call timer, a build tick/cross chip).
- One-row or two-row layout (apps on top, widgets below), bottom/left/right edge.
- Running apps from `NSWorkspace`, real icons, unpinned running apps shown after pinned ones.
- App folders (grid pop-up), file stacks such as Downloads (fan/grid/list, sort options), Trash
  (empty/full, drop files to trash, Empty Trash).
- Drop files on an app to open them with it; drag apps from Finder to pin them.
- Right-click menus (Keep in Dock, Show in Finder, New Window, Hide, Quit, Force Quit, window list)
  with the system Dock's shortcut hints (⌘N, ⌘H, ⌘Q, ⌥⌘⎋).
- Minimised windows as small cards before the Trash (when "Minimise windows into their app icon"
  is off); click one to bring it back.
- Global shortcuts: ⌥⌘D shows/hides Harbor, ⌥⇧⌘D toggles edit mode (Settings → Behaviour).
- Window previews on hover (ScreenCaptureKit thumbnails, focus/minimize/close).
- Auto-hide (never/always/when overlapped/full screen), separate dock per display, mirrored or
  follow-the-pointer modes, VoiceOver labels and actions.
- Hides the system Dock with `defaults` (autohide + long delay) and restores the original values.

**Widgets** (each in S/M/L, light/dark/glass/colorful tones, per-widget style pop-over)
- Analog, digital and world clock; Now Playing for Apple Music and Spotify (uses Homebrew's
  `media-control` if installed, otherwise AppleScript); calendar date and next event; weather
  (Open-Meteo, no API key); system stats (CPU, memory, disk, network, temperature, battery);
  focus timer; pixel pet "Pinch" the crab; GIF/image tile.

**Customization**
- Dock Spaces (saved layouts, optional own look per Space), six presets (Everyday, Studio,
  Developer, Minimal, Focus, Listening), shareable `.harborpreset` files, settings import/export.
- Edit mode: wiggle, remove, drag to reorder, undo/redo, add apps/folders/stacks/dividers,
  widget gallery with live previews.
- Settings window in System Settings style: Appearance, Layout, Behaviour, Spaces, Presets,
  Extensions, Permissions, Accessibility, About, with search.

**Plug-in system** (see [Docs/EXTENSIONS.md](Docs/EXTENSIONS.md))
- An extension is a folder with `manifest.json` in
  `~/Library/Application Support/Harbor/Extensions/`. It declares widgets and dock items, sizes,
  settings and the permissions it needs; Harbor shows a permission sheet and an
  installed/disabled/needs-permission/update/error state.
- Three runtimes: **script** (any executable printing JSON or SwiftBar-style text; no compiling),
  **web** (HTML/JS in a locked-down web view with a `window.harbor` bridge) and **native**
  (`.bundle` built against `HarborSDK`). Built-in widgets use the same SDK.
- Widgets and dock items take taps and file drops in every runtime (manifest `actions`, SwiftBar
  `bash=` actions, `harbor.onTap`/`onDrop`, `handleTap`/`handleDrop`).
- The `harbor` CLI (`swift build --product harbor-cli`) scaffolds (`harbor new script|web|native`),
  validates, runs scripts once, installs and live-reloads (`harbor dev`) extensions.
- Developer mode hot-reloads extension folders when they change, confirms each reload with a HUD
  near the dock, and shows a per-extension log (logger, script stderr, web console) with Copy/Clear.
- Misbehaving extensions are contained: 3 failures in 5 minutes (activation errors, script
  timeouts/crashes, web page crashes) turn an extension off ("Stopped responding 3×", Re-enable).
  Hold ⇧ at launch, or crash twice in a row, to start in **Safe Mode** with folder extensions paused.
- Examples in [Examples/](Examples): uptime and battery scripts, a world-clock web widget, a
  native bundle template, and Claude Code hooks.
- Optional **Claude Code status** plug-in (off by default): Claude Code hooks post JSON to a local
  socket; a widget and a dock item show each session's state.

## Architecture

Swift package with layered modules; see [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md).

```
HarborApp → HarborUI → HarborWidgets / HarborExtensionHost / ClaudeStatusPlugin
                     → HarborDesign → HarborSDK → HarborCore
                     → HarborPlatform → HarborCore
```

- `HarborCore`: Foundation-only domain (models, layout engine, magnification, `DockEditor` with
  invariants and undo, presets, manifests, permissions, parsers, state machines, service
  protocols, fakes). Runs and is tested on Linux.
- `HarborPlatform`: macOS adapters behind the service protocols (NSWorkspace, Accessibility,
  ScreenCaptureKit, EventKit, CoreLocation, IOKit/SMC, `defaults`).
- `HarborSDK`: the public extension API. `HarborDesign`: glass, squircle icons, tokens.
- `HarborUI`: `DockStore` (single source of truth) and all screens. `HarborApp`: composition root.
- `HarborCLI` (product `harbor-cli`): the extension developer tool; HarborCore only, builds on Linux.

Decisions, open-source research and per-area notes: [Docs/NOTES.md](Docs/NOTES.md) and
[Docs/notes/](Docs/notes). Open-source projects studied (inspiration only for GPL code):
DockDoor, alt-tab-macos, Stats (MIT, SMC/CPU code adapted with attribution), mediaremote-adapter,
SwiftBar, boring.notch.

## Untested

Everything that needs macOS was never run: the dock window, glass rendering, magnification feel,
every system service, widgets with real data, settings UI, extension loading, the Claude socket.
Pure logic is covered by unit tests: layout, magnification, editor invariants, presets, settings
store and migrations, manifests and permissions, script output and Claude hook parsing, weather
decoding, focus timer, pet, auto-hide, geometry, preset files.

## Known issues and likely first-build fixes

Compile risks (most likely first):
1. Liquid Glass API spelling (`glassEffect`, `Glass`) under `#if compiler(>=6.2)` in
   `HarborDesign/GlassBackground.swift`.
2. Slow type-checking of `DockRootView.scene(size:)`; split the expression if Xcode times out.
3. `EKAuthorizationStatus` / `CLAuthorizationStatus` switches (deprecated cases, warnings),
   `AEDeterminePermissionToAutomateTarget` pointer argument, CF casts in `AXElement`.
4. `onChange(of:initial:)`, `onPreferenceChange` closures and WebKit delegates may raise
   concurrency warnings with the newest SDK (warnings, not errors, in Swift 5 mode).
5. `NSImage.trashFullName` spelling; SMC struct layout (temperature shows "—" if wrong).

Behaviour to verify:
- Hover and magnification inside a non-activating panel while Harbor is in the background.
- Sheets and pop-overs (widget gallery, widget style) opened from the borderless dock panel may
  not take keyboard focus. The status menu opens the gallery in its own window as a workaround.
- Maximised windows can extend under the dock: macOS lets no third-party app reserve screen space.
- Badges come from the hidden system Dock via Accessibility; "needs attention" isn't available.
- If `~/.Trash` can't be read, Trash state is polled from Finder every 30 s (Automation prompt).
- Now Playing's AppleScript fallback polls every 2 s on a background queue while Music/Spotify run.
- Dropping a gallery widget exactly over an app icon may be refused; drop it on empty dock space.
- Per-widget settings (style pop-over → "This widget") override the extension-wide ones; a focus
  timer or pet with its own lengths/name runs separately from the shared one.
- After a crash the watchdog removes the long auto-hide delay; full restore happens on next launch.
- A rebuilt native extension bundle loads only after restarting Harbor.
- ⌥⌘D is also macOS's "Turn Dock Hiding On/Off". If the system keeps it, turn that shortcut off in
  System Settings → Keyboard → Keyboard Shortcuts → Launchpad & Dock.
- Minimised-window cards show a window glyph when ScreenCaptureKit can't capture the minimised
  window (most apps); the list is polled every 2 s while the option is on.
- "New Window" presses the app's own New Window / ⌘N menu item through Accessibility; without
  Accessibility it only reopens the app (a window appears only if it had none).
- No "Open at Login" for other apps: macOS has no supported API for it (see Docs/notes/dock.md).
- Web widgets using `harbor.onTap` may get a second tap from the dock tile's own tap gesture
  (try the world-clock example: one click should switch 12/24-hour time once).
- Web widgets with `"onDrop": true` rely on `unregisterDraggedTypes()` on the WKWebView; if WebKit
  re-registers, the page takes the drop instead of the dock.
- A script hook that finishes during a timer refresh doesn't re-refresh; the widget catches up at
  the next interval. Drops on a web extension's dock items (not widgets) are ignored.
