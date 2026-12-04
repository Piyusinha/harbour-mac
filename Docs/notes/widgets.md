# Built-in widgets: notes, decisions, risks

Owner: widgets work (HarborWidgets, HarborPlatform/{Media,Stats,Weather,Calendar}, HarborCore/Features/Widgets).

## What's here
- `BuiltinWidgetsExtension` (id `harbor.builtin`, runtime `builtin`): one `WidgetContribution` per
  `BuiltinWidget` case, manifest settings (24-hour clock, world clocks, temperature unit, weather city,
  focus durations, pet name, default GIF). Variants: clocks `analog`/`digital`; stats
  `all`/`cpu`/`memory`/`disk`/`network`/`temperature`.
- Views (S/M/L × light/dark/glass/colorful), laid out in the canvas's reference space (80 pt tall;
  S/M/L = 80/172/264 pt) by `WidgetCanvas` and scaled to the dock unit. They opt out of host
  padding with `.widgetContentMarginsDisabled()` because the design has its own insets.
- Shared, extension-owned view models (one service subscription for all instances):
  `NowPlayingModel`, `SystemStatsModel`, `WeatherModel`, `CalendarModel`, `FocusTimerModel`
  (persisted in extension storage, notifies on phase end), `PetModel` (persisted, 1 Hz while visible).
- Services: `NowPlayingService`, `SystemStatsService` (+ `SMCReader`), `WeatherService`,
  `EventKitCalendarService`.
- Pure logic + tests (Linux): media-control parser/merger, AppleScript output parser, Open-Meteo
  decoding + WMO mapping + SF Symbols, CPU/rate/SMC math, formatters, `FocusTimer`, `PixelPetBrain`
  + `PetSprites`, `ClockHands`/`DigitalTime`/`WorldClockCity`, `CalendarTileModel`.

## Research (inspiration / attribution)
- ungive/mediaremote-adapter (BSD-3) + ungive/media-control: MediaRemote is entitlement-gated since
  macOS 15.4; `media-control stream` emits `{type, diff, payload}` JSON lines; commands
  `play|pause|toggle-play-pause|next-track|previous-track|seek <seconds>`. We shell out to the
  Homebrew binary if present (no bundling of the framework yet).
- exelban/stats (MIT): CPU ticks via `host_processor_info` (32-bit counters, wrapping subtraction),
  memory via `host_statistics64`, `kern.memorystatus_vm_pressure_level`, network via `getifaddrs`
  `if_data`, SMC struct layout + per-chip temperature key lists (M1–M6, Intel). `SMCReader.swift` is
  adapted from `SMC/smc.swift` with attribution.
- boring.notch (GPL-3): looked at its now-playing UI for layout ideas only; no code used.
- Open-Meteo docs: `current=`, `hourly=`, `daily=`, `timezone=auto`, WMO weather codes table.
- Design: canvas `project/Widget.dc.html` (tones table, sizes, clock face, crab sprite grids).

## Risks / untested (not compiled on macOS yet)
- SMC struct layout must match the kernel's exactly; if temperature always shows "—", compare with
  stats' `SMCKeyData_t` (padding/alignment). Apple Silicon keys change per chip generation.
- `CGEventType(rawValue: ~0)` for "any input" idle time (pet sleeping) — common idiom, verify.
- AppleScript fallback needs Automation permission for Music/Spotify (prompt on first poll).
  NSAppleScript runs on one dedicated serial queue every 2 s while one of those apps runs (Review E).
- Info.plist must contain `NSLocationUsageDescription` / `NSLocationWhenInUseUsageDescription`,
  `NSCalendarsFullAccessUsageDescription` (+ `NSCalendarsUsageDescription`) and
  `NSAppleEventsUsageDescription`, or the system won't prompt (owned by the app shell).
- Hourly weather entries have no `is_day` in the core model; L layout approximates day as 06–18 local.
- Built-ins rely on the registry granting trusted built-in permissions automatically; otherwise
  services arrive as nil and widgets show "allow …" error states.
- `WeatherService.cityOverride` is set by casting `ExtensionServices.weather` to `WeatherService`;
  a fake/other implementation simply ignores the city setting.

## Review B

Fixed:
- Weather and Calendar refresh loops ended only on cancellation; they now exit once the model is released.
- Focus timer `skip()` now publishes the change.

Remaining risks:
- PetModel starts a stats subscription and never stops it while hidden.
- Per-widget config overrides are ignored for extension-wide settings (units, city, focus durations).
- NowPlaying AppleScript fallback runs on the main thread; `media-control --debounce=150` flag unverified;
  the service replays `nil` first so the widget briefly shows "Nothing playing".
- ClaudeSessionsModel uses an unqualified `Clock` (reviewer C's scope).

## Review E

Compile review of HarborApp, HarborDesign, HarborWidgets, HarborPlatform/{Media,Stats,Weather,Calendar},
Package.swift, project.yml and build-app.sh, read against the Xcode 26 SDK in Swift 5 mode.

Fixed:
- `DockWindowController`: the local `NSEvent` monitor called a main-actor method from a non-isolated
  handler; it now uses `MainActor.assumeIsolated` like the global monitor. `WindowOcclusion` (uses
  `NSScreen`) is `@MainActor`.
- `WidgetContext` helpers (`string`/`bool`/`double`) and `GIFWidget.init` are `@MainActor`: they read the
  main-actor `ExtensionContext`. `DecodedAnimation` is `@unchecked Sendable` (immutable frames handed
  from the decoding task to the main actor).
- Now Playing: AppleScript polling, commands and seeks run on one serial `scriptQueue`
  (`DispatchSourceTimer`, 2 s) instead of the main thread; artwork results hop to the same queue.
- Pixel pet: the CPU stats subscription now stops when no pet is visible. `SystemStatsModel` counts
  demand (`addDemand`/`removeDemand`); stats widgets and the pet each add demand while on screen.
- EventKit: removed the deprecated `.authorized` case (alias of `.fullAccess`) and the pre-macOS 14
  `requestAccess(to:)` branch (deployment target is 14).
- Calendar accessibility label and pet sprite offsets precomputed as typed locals (type-check time).

Checked without changes: `@main` entry, `NSPanel` init/style mask/collection behaviour, status item menu,
signal sources, `host_processor_info`/`vm_deallocate`, `host_statistics64` rebound, `getifaddrs`/`if_data`,
SMC `SMCKeyData` layout (matches exelban/stats) and `IOConnectCallStructMethod`, IOPowerSources,
CoreLocation delegate, `URLSession.data(for:)`, `CGImageSource` options, `Glass`/`glassEffect(_:in:)`
under `#if compiler(>=6.2)` + `#available(macOS 26.0, *)`.

Remaining risks:
- HarborSDK (outside this review): `WidgetContext.configuration(_:)` is non-isolated but calls the
  main-actor `ExtensionContext.setting(_:)`, which is an error in Swift 5 mode. Fix: mark it `@MainActor`
  (the helpers in HarborWidgets already are).
- `#if compiler(>=6.2)` assumes the Xcode 26 SDK; a 6.2 toolchain with an older SDK would fail on `Glass`.
- NSAppleScript off the main thread is common practice but Apple's docs historically recommend the main
  thread; if scripts misbehave, move `scriptQueue` work back to `DispatchQueue.main`.
- Now Playing still starts while only the pet is visible and never stops (shared model, no demand count).

