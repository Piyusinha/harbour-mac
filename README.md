<div align="center">

# ⚓ Harbor

**A smarter Dock for macOS.** Liquid Glass, live widgets, and a dock that shows the apps you
actually use, not the ones you pinned years ago.

![Harbor dock in dark glass: Focus timer and calendar widgets, Finder, Apps, and the apps used most](Docs/images/dock-dark.png)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI + AppKit](https://img.shields.io/badge/SwiftUI-AppKit-0A84FF)
![Tests](https://img.shields.io/badge/tests-473%20passing-34C759)

</div>

---

## Why Harbor

The system Dock is a fixed list. Harbor works out what belongs in your dock from how you use
your Mac, keeps it tidy, and adds live widgets in the same Liquid Glass slab.

<table>
<tr>
<td width="50%" valign="top">

### 🧠 Smart apps
Your most-used apps, ranked from macOS's own usage history (the days you used each app,
recent days counting most) plus what Harbor sees you switch to. Apps you never open don't take
up space. **Finder, Apps, Downloads and Trash are always there.**

</td>
<td width="50%" valign="top">

### 🗂 Live overflow stack
A few extra running apps get an icon; the rest go into **one stack** whose icon is a fanned pile
of the real app icons inside, and it changes as apps open and quit. Click it for an Apple-style
fan of apps rising in an arc.

</td>
</tr>
<tr>
<td valign="top">

### 🪟 Window previews
Hover an app to see its windows. Works with **Stage Manager**: windows in the side strip or on
another Space show their last snapshot instead of a tilted thumbnail.

</td>
<td valign="top">

### 🎛 Same rules everywhere
Every preset and Dock Space uses the same app rules. Presets change the look and the widgets,
never which apps show. Keep in Dock and Don't Suggest apply everywhere.

</td>
</tr>
</table>

<div align="center">

**Smart apps in light glass.** Finder and Apps first, then the apps used most. Extra running apps
sit in the stack before Downloads and Trash.

![Harbor in light glass with suggested apps, the overflow stack, Downloads and Trash](Docs/images/dock-light-smart-apps.png)

**The overflow stack.** Three running apps that didn't fit, shown as a live pile of their icons.

<img src="Docs/images/overflow-stack.png" alt="Overflow stack tile showing a fanned pile of three app icons next to Downloads and Trash" width="620">

</div>

---

## Quick start

Requirements: **macOS 14 or later** (macOS 26+ for Liquid Glass) and **Xcode 26 or later**.

```bash
git clone https://github.com/Piyusinha/harbour-mac && cd harbour-mac

# Build a real Harbor.app (needed for permissions) and launch it
OPEN=1 scripts/build-app.sh                  # → dist/Harbor.app

# Sign with your own certificate so macOS remembers permissions across rebuilds
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" OPEN=1 scripts/build-app.sh

swift test                                    # unit tests
```

Other ways to run it: `open Package.swift` in Xcode (scheme **Harbor**), or
`brew install xcodegen && xcodegen && open Harbor.xcodeproj`.

On first launch Harbor walks you through a look, permissions and hiding the system Dock.
Everything is optional. **Quitting Harbor from its menu bar icon always brings the system Dock
back**, and a watchdog restores it if Harbor crashes.

> **Tip:** with the default ad-hoc signature macOS treats every build as a new app and asks for
> permissions again. Pass `SIGN_IDENTITY` (see above) to avoid that.

### Permissions

| Permission | What it's for |
|---|---|
| Accessibility | Window titles and lists, previews, minimise/close, badges from the system Dock, "New Window" |
| Screen Recording | Window preview thumbnails |
| Automation (Finder, Music, Spotify) | Opening and emptying the Trash, Now Playing fallback |
| Calendars | Calendar widget |
| Location | Weather widget (or set a city in the widget's settings) |

A window preview that's missing a permission says which one and has an **Allow…** button.

---

## How the dock decides what to show

```
 Finder · Apps · kept apps · suggested apps · a few running apps · [stack] │ Downloads · Trash
```

| Section | What goes there |
|---|---|
| **Always** | Finder first; the Apps launcher; Downloads and Trash at the end |
| **Kept** | Apps you chose with **Keep in Dock**, in every Space |
| **Suggested** | Your most-used apps (8 by default). Long-term habit from Spotlight's usage history (`kMDItemUsedDates`, a day of use counts half after three weeks, nothing older than 90 days) plus Harbor's own count of app switches. Ordered by habit so they don't reshuffle while you work |
| **Running** | Other open apps: up to 5 by default get an icon. The frontmost app always does, then the most used. Fewer when the screen is narrow |
| **Stack** | Every other open app, most recently used on top |

Menu-bar-only apps are never suggested. When the same app is installed twice (for example
Android Studio and Android Studio Preview), the regular release wins.

**Right-click an app:** Keep in Dock · Don't Suggest.
**Right-click the dock:** how many apps to suggest, turn suggestions off (each Space then shows its
own fixed list), bring hidden suggestions back.
**Right-click the stack:** how many open apps get their own icon.

---

## Features

**Dock**
- Liquid Glass (`glassEffect` on macOS 26+, blur fallback) in Light, Dark, Clear and Tinted,
  with any colour or the wallpaper's colour per display. Adjustable glass opacity, icon size and
  Dock-style magnification.
- Running indicators (dot, line or glow), hover labels, badges, launch and attention bounce, live
  progress rings and status pills set by extensions ("Exporting · 42 %", a call timer).
- One row, or two rows with the **widget row appearing on hover** above the apps (the app icons
  never move under the pointer). Dock on the bottom, left or right edge.
- App folders, file stacks such as Downloads (fan, grid or list), and a Trash that knows when it's
  full without Full Disk Access and opens Finder's own Trash window.
- Drop files on an app to open them with it; drag apps from Finder to keep them.
- Right-click menus like the system Dock's, with shortcut hints (⌘N, ⌘H, ⌘Q, ⌥⌘⎋).
- Minimised windows as cards before the Trash (when "Minimise windows into their app icon" is off).
- Global shortcuts: ⌥⌘D shows or hides Harbor, ⌥⇧⌘D toggles edit mode.
- Auto-hide (never, always, when overlapped, full screen), a dock per display, VoiceOver labels and
  actions, Reduce Motion and Increase Contrast.

**Widgets** (S/M/L, light, dark, glass or colourful, with a per-widget style pop-over)
- Analog, digital and world clock · Now Playing (Apple Music, Spotify) · calendar date and next
  event · weather (Open-Meteo, no API key) · system stats (CPU, memory, disk, network,
  temperature, battery) · focus timer · pixel pet "Pinch" the crab · GIF or image tile.

**Customization**
- Dock Spaces (saved layouts, optionally with their own look) and six presets: Everyday, Studio,
  Developer, Minimal, Focus and Listening. Share presets as `.harborpreset` files; import and
  export all settings.
- Edit mode: wiggle, remove, drag to reorder, undo/redo, add folders, stacks and dividers, and a
  widget gallery with live previews.
- A Settings window in the style of System Settings, with search.

---

## Extensions

Harbor has a plug-in system for new widgets and dock items. See [Docs/EXTENSIONS.md](Docs/EXTENSIONS.md).

- An extension is a folder with a `manifest.json` in `~/Library/Application Support/Harbor/Extensions/`.
  It declares widgets, dock items, sizes, settings and the permissions it needs; Harbor shows a
  permission sheet and its state (installed, disabled, needs permission, update, error).
- Three runtimes: **script** (any executable printing JSON or SwiftBar-style text, no compiling),
  **web** (HTML/JS in a locked-down web view with a `window.harbor` bridge) and **native**
  (a `.bundle` built against `HarborSDK`). The built-in widgets use the same SDK.
- The `harbor` CLI (`swift build --product harbor-cli`) scaffolds (`harbor new script|web|native`),
  validates, runs and live-reloads (`harbor dev`) extensions.
- Developer mode hot-reloads extensions and shows a per-extension log.
- Misbehaving extensions are contained: 3 failures in 5 minutes turn one off. Hold ⇧ at launch, or
  crash twice in a row, to start in **Safe Mode**.
- Examples in [Examples/](Examples): uptime and battery scripts, a world-clock web widget, a native
  bundle template, and an optional **Claude Code status** plug-in (off by default).

---

## Architecture

A Swift package with layered modules. Details in [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md).

```
HarborApp → HarborUI → HarborWidgets / HarborExtensionHost / ClaudeStatusPlugin
                     → HarborDesign → HarborSDK → HarborCore
                     → HarborPlatform → HarborCore
```

| Module | Role |
|---|---|
| `HarborCore` | Foundation-only domain: models, layout engine (smart apps, overflow stack), app-usage ranking, magnification, `DockEditor` with undo, presets, manifests, parsers. Also builds and tests on Linux |
| `HarborPlatform` | macOS adapters: NSWorkspace, Spotlight usage history, Accessibility, ScreenCaptureKit, EventKit, CoreLocation, IOKit/SMC |
| `HarborSDK` · `HarborDesign` | The public extension API · glass, squircle icons, design tokens |
| `HarborUI` · `HarborApp` | `DockStore` (single source of truth) and every screen · the composition root |
| `HarborCLI` | The `harbor` extension developer tool |

Decisions and research notes: [Docs/NOTES.md](Docs/NOTES.md) and [Docs/notes/](Docs/notes).
Projects studied (ideas only for GPL code): DockDoor, alt-tab-macos, Stats (MIT, SMC/CPU code
adapted with attribution), mediaremote-adapter, SwiftBar, boring.notch.

---

## Status and known issues

Harbor builds and runs on macOS (tested on macOS 27 with Xcode's Swift 6.4); its 473 unit tests
pass. A manual test plan is in [Docs/TESTING.md](Docs/TESTING.md).

- With **Stage Manager**, a window in the side strip can't be captured live; its preview is the
  last snapshot taken while it was on stage (the app's icon until then).
- Maximised windows can extend under the dock: macOS lets no third-party app reserve screen space.
- Badges are read from the hidden system Dock through Accessibility; "needs attention" isn't available.
- Sheets and pop-overs opened from the borderless dock panel may not take keyboard focus; the menu
  bar icon opens the widget gallery in its own window instead.
- ⌥⌘D is also macOS's "Turn Dock Hiding On/Off". If macOS keeps it, turn that shortcut off in
  System Settings → Keyboard → Keyboard Shortcuts → Launchpad & Dock.
- No "Open at Login" for other apps: macOS has no supported API for it.
- A rebuilt native extension bundle loads only after restarting Harbor.
