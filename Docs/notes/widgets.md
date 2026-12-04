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
  NSAppleScript runs on the main thread every 2 s while one of those apps runs.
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
