# HarborPlatform notes (worker 1)

## What's here
| File | Contract | Notes |
|---|---|---|
| Support/OSLogLogger.swift | HarborLogger | `os.Logger`, subsystem `app.harbor`, messages logged `.public` |
| Support/ProcessRunner.swift | — | sync `Process` wrapper with timeout; `osascript` for AppleScript (thread-safe, unlike NSAppleScript) |
| Support/DirectoryWatcher.swift | — | kqueue `DispatchSource` + debounce |
| Support/UserDefaultsKeyValueStore.swift | KeyValueStoring | JSON-encoded values under a prefix |
| Apps/WorkspaceRunningAppsService.swift | RunningAppsProviding | regular apps only, excludes Harbor itself |
| Apps/WorkspaceAppController.swift | AppControlling | `openApplication` (sends reopen like the Dock), `activate()` (macOS 14 API) |
| Apps/IconProvider.swift | — | NSCache by key+size; generic `.applicationBundle` fallback |
| Accessibility/AXElement.swift | — | typed AX wrapper + `_AXUIElementGetWindow` declaration |
| Accessibility/DockBadgeService.swift | BadgeProviding | polls the system Dock's AX tree every 3 s while subscribed and present (see Performance review) |
| Files/FileStackService.swift | FileStackProviding | shared watcher per stack/sort; packages count as files |
| Files/TrashService.swift | TrashProviding | `~/.Trash` watch; Finder AppleScript fallback when unreadable |
| Windows/WindowService.swift | WindowProviding | AX listing + CGWindowList layer/alpha; ScreenCaptureKit thumbnails with 1.5 s timeout and 2.5 s cache |
| Displays/ScreenDisplayService.swift | DisplayProviding | ids = `CGDisplayCreateUUIDFromDisplayID` strings; `screen(withIdentifier:)` helper |
| System/SystemDockController.swift | SystemDockControlling | snapshot saved before first change; `restoreIfNeededAfterCrash()` for the app delegate |
| System/PermissionsService.swift | PermissionsProviding | AX, screen capture, EventKit, CoreLocation, Apple Events, FDA heuristic |
| System/LaunchAtLoginService.swift | LaunchAtLoginControlling | `SMAppService.mainApp` |

Pure, Linux-tested helpers in `HarborCore/Features/Platform`: `FileStackSorter`, `SystemDockDefaults` (+ `SystemDockSnapshot`),
`DockTileParsing`, `WindowFiltering` (+ `RawWindow`), `ExpiringLRUCache`, `SystemSettingsLinks`.
`HarborCore/Services/Fakes.swift` has a fake for every service protocol (plus `InMemoryKeyValueStore`, sample data).

## Research (inspiration only for GPL)
- DockDoor (GPL-3): `DockObserver` walks the Dock AX tree (app → AXList → tiles, subrole `AXApplicationDockItem`, `AXURL`);
  `PrivateApis.swift` declares `_AXUIElementGetWindow`; `LiveWindowCapture` uses `SCContentFilter(desktopIndependentWindow:)`.
  Harbor re-implemented these ideas independently; no code copied.
- alt-tab-macos (GPL-3) via DockDoor's attribution comment: same private API family. Not used.
- stats (MIT): not needed in this slice (worker 2 uses it for sensors).
- System Dock hiding via `autohide` + large `autohide-delay` is the common public technique (uBar/LaunchMe style docs, many dotfiles).

## Decisions
- AppleScript always through `/usr/bin/osascript` on background queues: NSAppleScript is main-thread bound.
- `isSystemDockHidden` requires both a saved snapshot and Dock values that look hidden, so it doesn't lie after a manual change.
- Window listing without Accessibility falls back to CGWindowList (on-screen only; titles need Screen Recording).
- Badges: the Dock exposes `AXStatusLabel`; attention/bounce isn't exposed, so `attention` is always empty (documented).

## Core fixes made while testing
- `DockEditor.makeFolder` now keeps the dock's left-to-right order instead of selection order.
- Test pitfall documented: `Broadcaster.subscribe` returns a `HarborSubscription` that cancels on deinit, so `_ = subscribe(...)`
  receives only the replayed value. Callers must store it (`.store(in:)`).

## Untested / risks (no macOS compiler here)
- Nothing in HarborPlatform has been type-checked. Most likely compile nits: `AXElement.attribute` generic casts of CF types
  (may warn "always succeeds"), `CLAuthorizationStatus` switch exhaustiveness on macOS, `EKAuthorizationStatus` deprecated cases,
  `AEDeterminePermissionToAutomateTarget` pointer parameter type.
- `SCShareableContent` is fetched at most once per second; heavy hover sweeps may still cost ~50–150 ms per first capture.
- DockBadgeService depends on the system Dock still running (it does; we only auto-hide it). Badge text for apps in folders
  of the system Dock isn't read.
- TrashService fallback asks Finder every 30 s, which triggers an Automation prompt the first time.
- Full Disk Access detection is a heuristic.
- ~~`ProcessRunner.run` busy-waits with 10 ms sleeps~~ fixed in the Performance review (semaphore + concurrent pipe draining); still synchronous, so call it off the main thread.

## Review C (compile/self-review pass)
Fixed:
- `WindowService.thumbnail`: the timeout didn't work (a task group waits for every child, including the
  non-cancellable ScreenCaptureKit call). Now a resume-once continuation races capture vs. timer.
- `WindowService`: the `SCShareableContent` cache is now lock-protected.
Checked and left: AX helpers, `_AXUIElementGetWindow`, `CGDisplayCreateUUIDFromDisplayID`, `AEDeterminePermissionToAutomateTarget`
(`aeDesc` pointer), SMAppService, os.Logger privacy, DirectoryWatcher/DispatchSource, Broadcaster/Subscription locking (no
re-entrancy deadlock: handlers run outside locks).
Remaining risks:
- `EKAuthorizationStatus`/`CLAuthorizationStatus` switches omit deprecated cases → warnings, not errors.
- `TrashService` falls back to polling Finder every 30 s when `~/.Trash` isn't readable (needs Full Disk Access); that
  triggers an Automation prompt at first launch.
- `ProcessRunner` reads pipes after exit: fine for `defaults`/`osascript`, would stall on >64 KB output.

## Review L (compile pass)
No changes needed. Re-read every file against HarborCore contracts (protocol signatures incl. async/throws,
`RawWindow`, `WindowFiltering`, `ExpiringLRUCache`, `DockTileParsing`, `SystemDockDefaults`, `MediaControl*`,
`OpenMeteo`), Darwin/IOKit pointer use (`host_processor_info`/`vm_deallocate`, `host_statistics64` rebound,
`getifaddrs`/`if_data`, `IOConnectCallStructMethod`, IOPS Unmanaged), ScreenCaptureKit (macOS 14 APIs) and
escaping-closure `self.` use. HarborPlatform imports AppKit/Foundation only (no Combine), so its
`-> Subscription` return types are not ambiguous; HarborUI/SDK files that also import SwiftUI are (see widgets.md, Review L).
Remaining risks: warnings only (deprecated auth-status cases, `noasync` NSLock use in `WeatherService`'s async methods,
AppKit main-actor APIs such as `NSScreen` used from nonisolated code: imported as @preconcurrency).

## Performance review (2026-12-04)

Harbor is always running, so every wake-up, AX/Apple Event round trip and SwiftUI invalidation is
paid all day. This pass made background work follow one rule: **run only while someone can see the
result**. New shared pieces:

| Piece | Where | What |
|---|---|---|
| `Broadcaster.publishIfChanged` | HarborCore/Support | compare + store under one lock; identical values never reach subscribers |
| `ActivityState` / `ActivityMonitor.shared` | HarborCore/Features/Platform/ActivityPolicy.swift | sleep, display sleep, screen lock, fast user switching, per-dock revealed state; change-only delivery |
| `PollPolicy` | same | `interval(base:subscribers:activity:whenHidden:)` → interval or nil (paused); `tolerance(for:)` = 10 % (50 ms…5 s) |
| `DockPointerPolling` | HarborCore/Features/Dock/AutoHideController.swift | when a dock window needs a pointer timer at all |
| `AnimationFramePlan` | HarborCore/Features/Widgets | GIF frame budget (40 MB / 150 frames), even frame dropping that keeps loop length, redraw cadence |
| `SystemActivityObserver` | HarborPlatform/System | NSWorkspace will/didSleep, screensDid(Sleep/Wake), session(Resign/Become)Active, `com.apple.screenIsLocked/Unlocked` → monitor; notifications only; started lazily by the first poller |
| `AdaptivePollTimer` | same file | DispatchSource timer re-armed with leeway when `PollPolicy` changes; cancelled while paused; fires once on resume |

Tests: `Tests/HarborCoreTests/PerformancePolicyTests.swift` (dedupe, activity, reentrancy, poll intervals,
tolerance, wake-up estimate, pointer polling, frame plan, minimised-window monitor gating).

### Findings and fixes (before → after)

| # | Where | Before | After |
|---|---|---|---|
| 1 | `DockWindowController` (HarborApp) | 10 Hz `Timer` per display, forever, no tolerance: **600 wake-ups/min/display**, each also copying the full CGWindowList once a second (60/min) | Timer only while the panel takes clicks, an auto-hide delay is pending (0.1 s) or in *when overlapped* mode (1 s, tolerance 0.1 s). *Full screen only* (the default) re-checks on Space switch / app activation, which full screen always causes. Window list read only in modes that use it. Idle: **0** |
| 2 | `DockBadgeService` | AX poll every 2 s with 5 separate AX reads per Dock tile (~75 IPC messages per poll), forever while subscribed, also when locked/asleep | 3 s, one `AXUIElementCopyMultipleAttributeValues` per tile (subrole, URL, status label; title/running were unused), Dock pid cached; ×5 slower while every dock is hidden (immediate poll on reveal); paused while away. ~2250 → ~360 AX messages/min |
| 3 | `SystemStatsService` | sampled while subscribed, also when hidden/locked; disk capacity (`volumeAvailableCapacityForImportantUsage`, slow) and IOPS battery every sample | pauses while no dock is on screen (stats only feed widgets/pet); disk cached 60 s, battery 30 s, SMC 5 s; leeway 10 % |
| 4 | `NowPlayingService` (AppleScript backend) | 2 s timer while subscribed even with no player running; every query is an Apple Event that also wakes Music/Spotify | event-driven: `com.apple.Music.playerInfo` / `com.spotify.client.PlaybackStateChanged` trigger one query; 10 s safety poll only while a player runs (×3 while hidden, paused while away); launch/quit of the players re-arms. media-control stream lines deduped (`publishIfChanged`) |
| 5 | `TrashService` fallback | `osascript` every 30 s from launch, subscribed or not, asleep or not | 60 s, only while subscribed and present (×2 while hidden); kqueue path unchanged (no polling) |
| 6 | `ProcessRunner` | busy-wait `usleep(10 ms)` loop while the child runs (100 wake-ups/s per spawn); pipes read after exit (stall > 64 KB) | waits on a semaphore from `terminationHandler`; pipes drained concurrently |
| 7 | `WindowService` | `CGWindowListCopyWindowInfo` once **per app** per listing (the minimised shelf lists every app every 2 s); AX element cache never pruned (grew with every window ever listed) | one shared window-list copy per 0.5 s; element cache replaced per process on each listing |
| 8 | `MinimizedWindowsMonitor` (Core) | 2 s while the shelf is on, always | 3 s, ×5 while hidden, paused while away (`PollPolicy`); change-only publish |
| 9 | `FileStackService` | every kqueue event (downloads touch the folder constantly) republished the full list | `publishIfChanged` |
| 10 | Running apps / displays / trash | compare-then-publish outside the lock | `publishIfChanged` (atomic) |

Checked and left: `DirectoryWatcher` (kqueue + 0.3 s debounce, no polling), `ScreenDisplayService`
(notification-driven), `IconProvider` (NSCache 400, keyed by integer size; icon size is fixed per
appearance, so no size churn), `WallpaperSampler` (≤ 64 px ImageIO thumbnail off the main thread),
`EventKitCalendarService` (notification-driven), `WeatherService` (15 min cache), thumbnails (2.5 s
expiring LRU, 48 entries, ScreenCaptureKit at fitted size).

### Steady-state wake-ups per minute (one display, *Everyday* preset, nothing happening)

Everyday = analog clock (seconds hand), Now Playing, calendar, weather, stats, focus timer (idle), pet;
auto-hide *full screen only*; Music not running; `~/.Trash` readable; no `media-control`.

| Source | Before | After: dock visible | After: dock auto-hidden | After: locked / display asleep |
|---|---|---|---|---|
| Dock pointer timer | 600 (+60 window-list copies) | 0 | 0 | 0 |
| Badges (AX) | 30 | 20 | 4 | 0 |
| Stats sampling | 30 | 30 | 0 | 0 |
| Pet step | 60 | 60 (aligned to whole seconds with the clock) | 0 | 0 |
| Analog clock seconds hand | 60 | 60 (same second boundary) | 0 | 0 |
| Now Playing poll | 30 | 0 | 0 | 0 |
| Calendar redraw + reload loop | 1.2 | 1.2 | 0.2 | 0.2 |
| Claude prune | 2 | 0 (only with sessions) | 0 | 0 |
| Weather, wallpaper re-check | 0.4 | 0.4 | 0.4 | 0.4 |
| **Total timer fires** | **~813** (+60 CG copies, ~2250 AX msgs) | **~172**, of which ~120 coalesce on whole seconds | **~5** | **< 1** |

`PollPolicy.wakeUpsPerMinute` reproduces these sums. The remaining visible-dock cost is the 1 Hz
seconds hand and pet, both by design; Reduce Motion or removing them leaves ~52/min.

### Findings outside this scope (HarborUI / HarborApp; listed, not changed)
- `BounceModifier` (DockTiles): attention bounce uses `TimelineView(.animation)` (display rate) for as
  long as attention is set; consider `.animation(minimumInterval: 1/30, paused: !isDockOnScreen)`.
  `Wiggle` (edit mode only) likewise could cap at 30 fps.
- `DockMinimizedWindowTile`: `NSImage(data:)` PNG decode happens lazily on the main thread at draw;
  decode via ImageIO off-main like `ArtworkDecoder` (HarborWidgets).
- `WallpaperTintObserver`: 180 s timer (tolerance 30 s) runs even when wallpaper tint is off (0.3/min).
- `MinimizedWindowsMonitor` still polls; per-app `AXObserver` (`kAXWindowMiniaturizedNotification`)
  would make it event-driven.
- `IconProvider` is never invalidated when an app updates its icon (correctness, not cost).
- `WeatherService` reverse-geocodes on every forecast fetch (one extra request per 15 min); could cache by coordinate.
