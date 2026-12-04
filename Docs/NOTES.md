# Build notes, decisions and learnings

Running log kept while building Harbor overnight (2026-12-04/05). Newest at the bottom of each section.

## Environment
- Built in a Linux cloud container without Xcode. `HarborCore` is compiled and unit-tested with
  Swift 6.0.3 on Linux. Every other module is only **syntax-checked** (`swiftc -parse`), not
  type-checked: expect some compile errors on first macOS build. See README "Known issues".
- Since then every module is also type-checked against hand-written SDK stand-ins
  (`scripts/stub-typecheck.sh`, `stubs/`); see Docs/notes/stub-typecheck.md for limits.

## Open-source research (inspiration, no GPL code copied)
- **DockDoor** (GPL-3, ejbills/DockDoor): dock hover window previews. Uses AX to list windows,
  `_AXUIElementGetWindow` to map AX → CGWindowID, private `CGSHWCaptureWindowList` or
  ScreenCaptureKit to capture. Harbor uses the public ScreenCaptureKit
  `SCScreenshotManager.captureImage` path plus the `_AXUIElementGetWindow` declaration.
- **alt-tab-macos** (GPL-3): same private API family; not used directly.
- **Stats** (MIT, exelban/stats): CPU via `host_processor_info` tick deltas, memory via
  `host_statistics64`, network via `getifaddrs` byte counters, temperature via the SMC (`AppleSMC`
  IOService) with per-chip key lists (e.g. `Tp09`, `Tp0T` on M1; `TC0P` on Intel).
- **mediaremote-adapter** (BSD-3, ungive): since macOS 15.4 MediaRemote only works for entitled
  processes; the adapter runs a helper through `/usr/bin/perl`. Its CLI `media-control stream`
  prints JSON lines `{type, diff, payload}`. Harbor prefers `media-control` if installed
  (Homebrew), and falls back to AppleScript for Music and Spotify.
- **SwiftBar** (MIT): plug-in = executable whose stdout lines carry `| key=value` params and a
  refresh interval. Harbor's *script* extensions accept the same text format or JSON.
- **boring.notch** (GPL-3): now-playing UI ideas only.

## Decisions
- Swift tools 5.10 / Swift 5 language mode: avoids strict-concurrency errors on a first build.
- macOS 14 minimum (ScreenCaptureKit screenshots, Observation-era SwiftUI, SMAppService);
  Liquid Glass (`glassEffect`) behind `if #available(macOS 26, *)` with a material fallback.
- Badges for other apps: read from the hidden system Dock via Accessibility (`AXStatusLabel` on
  dock items), because there is no public API.
- Native extension bundles link with `-undefined dynamic_lookup` against the host's exported
  symbols, so there is only one copy of SDK types at runtime.

## Name clashes found by review (fixed)
- `Clock` → `HarborClock` (Swift stdlib `Clock` protocol).
- `Subscription` → `HarborSubscription` (Combine's `Subscription` protocol, visible via SwiftUI).
- `Rect` → `HarborRect` (MacTypes' QuickDraw `Rect`, visible via Foundation/AppKit on macOS).
Rule: prefix new core type names that sound generic.
