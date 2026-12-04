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
| Accessibility/DockBadgeService.swift | BadgeProviding | polls the system Dock's AX tree every 2 s while subscribed |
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
- `ProcessRunner.run` busy-waits with 10 ms sleeps; only use off the main thread for `defaults`/`killall` (fast) and osascript.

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
