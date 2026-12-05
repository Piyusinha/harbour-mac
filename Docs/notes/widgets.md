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
- Hourly weather entries carry Open-Meteo's `is_day` (`WeatherReport.Hour.isDaylight`); only when the
  provider omits it does `isDaytime()` approximate day as 06–18 local.
- Built-ins rely on the registry granting trusted built-in permissions automatically; otherwise
  services arrive as nil and widgets show "allow …" error states.
- The weather city is passed per call (`WeatherProviding.currentWeather(unit:city:)`), so
  HarborWidgets no longer imports HarborPlatform and extensions can't change each other's city.

## Review B

Fixed:
- Weather and Calendar refresh loops ended only on cancellation; they now exit once the model is released.
- Focus timer `skip()` now publishes the change.

Remaining risks:
- PetModel starts a stats subscription and never stops it while hidden.
- ~~Per-widget config overrides are ignored for extension-wide settings~~ (fixed, see "Per-widget settings").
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


## Design fidelity

Compared against the canvas (`project/Widget.dc.html`, catalog board `project/Widgets.dc.html`), every
family at S/M/L (80/172/264 × 80 at an 80 pt unit) in light/dark/glass. "Fixed" items are in code now.

All widgets
- Scaling: `WidgetCanvas` laid content out at 80 pt and enlarged it with `scaleEffect`, which scales
  rendered text as a bitmap (soft type at large icon sizes). Fixed: content is laid out at its final size;
  every canvas length and font goes through `DesignScale` (`WidgetRenderInfo.scale` × 72/80, i.e. unit/80,
  see `WidgetDesign.designScale`), fonts through the SDK's `Font.widgetText`/`widgetRounded(scale:)`.
- Letter spacing used fixed points (0.5/0.6); now em × size from the canvas (`DesignScale.tracking`).
- Rings were drawn edge to edge with a 6 pt stroke; the canvas uses a 40-unit viewBox, r = 16, stroke 4
  (4.5 for L stats), i.e. path 80 % of the box. Fixed in `RingGauge` (`WidgetDesign.Ring`).
- Left: tile backgrounds/shadows per tone come from `HarborDesign.WidgetToneBackground` (outside this
  scope). Its light fill is a white→#F2F2F7 gradient and the dark fill a #2C2C30→#1C1C1E gradient; the
  canvas uses flat rgba(255,255,255,0.9) / rgba(28,28,30,0.92) and no drop shadow on glass. Corner radius
  (25 % of the height) matches.

Analog clock
- S/M/L layout, face, ticks, hands and seconds hand matched already.
- M: the AM/PM suffix was SF Pro regular; canvas inherits rounded 600. Fixed.
- L: up to three world clocks could be listed; the canvas shows two (London, Tokyo). Fixed (max 2).

Digital clock
- S caption ("PM · THU") and the tile's AM/PM label were SF Pro; the canvas block is SF Rounded. Fixed.
- Tracking −0.02em on the S time, tiles 73 × 62 / 11 pt corners / 44 pt bold, hairline at 31 pt: matched.

Now Playing
- Placeholder artwork radii were fixed 30/40 pt and layered differently from the CSS (warm highlight on
  top). Fixed: stops at 42 %/58 % of the tile, warm highlight above the violet glow.
- S play button lacked the frosted blur (backdrop-filter). Fixed (ultra-thin material under 30 % white).
- Icon glyphs were larger than the canvas SVGs (S 14, M 11, L 15, skip 13 pt boxes). Fixed.
- L showed "0:00" as the length when the player reports none; now "–:––" (`WidgetDesign.trackLength`).
- Empty/loading state (not on the canvas): keeps the 62 pt tile and the title/subtitle type sizes.

Calendar
- The date column used SwiftUI's natural line height (~1.2) instead of CSS line-height 1, so it stood
  ~12 pt taller. Fixed by framing each line to its font size.
- Week strip distributed circles evenly; the canvas uses space-between (edge to edge). Fixed.
- Event bars used 1.5 pt corners; canvas 2 pt on a 3 pt bar (capsule). Fixed.
- Without the calendar permission the widget said "No more events today" and reported `.ready`; it now
  says access is off and reports `.error`. Empty day: "No more events / Enjoy the rest of today".
- Event times are clock times as on the canvas ("2:00 PM", "14:00" with the 24-hour setting); relative
  text only within 10 minutes of the start ("in 7 min") or while it runs ("Now"). See below.

Weather
- Sky followed only the forecast's day/night; the canvas draws the night sky in the dark tone. Fixed:
  night sky in the dark tone or at night (`WidgetDesign.weatherUsesNightSky`).
- Icons: S 18 pt (was 15), M 48 pt (was 40), L 20 pt boxes; symbols are now sized to the box.
- M/L subtitle always read "Condition · H L" and got squeezed; now the long form only when it fits,
  else the bare condition, as on the canvas ("Mostly Sunny"). Hourly labels are "8PM" (no space).
- Hourly columns are spread edge to edge (space-between) instead of equal widths.
- Loading showed "Loading…" text; now a redacted skeleton of the real layout.
- Hourly icons use Open-Meteo's hourly `is_day` (fixed). Left: the canvas's dark tone uses moon icons for
  all hours; we follow the real day/night instead.

System stats
- Rings: see "All widgets". L temperature ring progress used °C/100; the canvas uses °C × 1.2 %. Fixed
  (`WidgetDesign.temperatureRingFraction`).
- M "Temp" row showed "47°"; the canvas shows "47°C". Fixed (L ring keeps "47°").
- Loading/permission placeholder ring was centred in M/L; it now sits where the CPU ring will appear.
- Single-metric variants (`cpu`, `memory`, …) are not on the canvas; they reuse the S ring.

Focus timer
- L had Skip and Reset pills; the canvas has only Reset and the extra pill overflowed 264 pt. Fixed:
  Reset only, Skip is an accessibility action.
- Ring stroke and pill geometry (24 pt start/pause, 22 pt reset) now scale with the unit.

Pixel pet / GIF
- L Feed pill was placed with a guessed 52 pt width; now pinned top-right with the canvas's 9 pt inset.
- L walk range ended 12 pt from the right; the canvas stops at x 205 (20 pt). Fixed.
- Sprite, sand, text and Feed geometry now scale with the unit (pixel = 3 canvas pt).
- GIF: same full-bleed frame; the chooser prompt now scales.

## Review L (compile pass, after the design-fidelity UI changes)
Fixed:
- `HarborSubscription` was ambiguous for type lookup in `WidgetModels.swift` (imports Combine) and
  `BuiltinWidgetsExtension.swift` (SwiftUI re-exports Combine): Combine declares `protocol Subscription`.
  Type annotations now say `HarborCore.Subscription` (reproduced on Linux with stand-in modules; expression
  uses like `Subscription { … }` resolve fine, only type references are ambiguous).
Checked and left: every SDK/Core symbol used by the widgets (WidgetContext/ExtensionContext main-actor use,
`WidgetRenderInfo`, `WidgetMetrics`, `WidgetDesign`, `WidgetFormat`, `CalendarTileModel`, `DigitalTime`,
`ClockHands`, `PetSprites`, `FocusTimer`, manifest/ConfigField initialisers), CGFloat/Double conversions in
`DesignScale`/`WidgetCanvas`/gauges, ViewBuilder bodies, ternaries, optional chains, `[weak ctx]` on an optional.
Remaining risks (warnings only in Swift 5 mode): `GIFModel.load` captures `weak self` in a detached task;
`NSApp.activate(ignoringOtherApps:)` is deprecated on macOS 14.
Outside this scope, same ambiguity: `HarborSDK/ExtensionContext.swift` (`-> Subscription`),
`ClaudeStatusPlugin/ClaudeStatusExtension.swift`, `HarborUI/State/DockStore.swift` (`Set<Subscription>`),
`HarborUI/Dock/DockPopups.swift`.

## Performance review (2026-12-04)

See [platform.md → Performance review](platform.md#performance-review-2026-12-04) for the shared
`ActivityMonitor` / `PollPolicy` and the wake-up table. Widget-side changes (before → after):

| Widget / model | Before | After |
|---|---|---|
| All TimelineViews | `.periodic(from: Date(), by: n)` ran while the dock was hidden or the screen locked; ticks at an arbitrary sub-second offset (a minute display could lag 59 s) | `AlignedTimelineSchedule(every:paused:)` (Shared/WidgetActivity.swift): ticks on whole seconds/minutes, yields only the start date while paused (no timer), ≥ 60 s in `.lowFrequency` mode. Paused unless `WidgetActivity.shared.isDockOnScreen` |
| Analog clock | 1 Hz always | 1 Hz only while visible (seconds hand); 60 s with Reduce Motion |
| Digital clock | 1 Hz in every size | 1 Hz only in Large (shows `:ss`); S/M once a minute, on the minute |
| Now Playing | 1 Hz playing / 60 s paused, also hidden | 1 Hz only while playing and visible; static otherwise. `info`/`hasReceivedFirstValue` assigned only on change (each `@Published` assignment invalidated the widget). Artwork decoded off-main at ≤ 256 px (`ArtworkDecoder`, ImageIO `ShouldCacheImmediately`) instead of `NSImage(data:)` decoding full size on the main thread at first draw |
| Calendar | `.everyMinute`, also hidden; 5-min reload and every EventKit change burst reassigned `events`/`authorization` | aligned 60 s, paused when hidden; assigns only changes |
| GIF | up to 300 frames × 512 px decoded (≈ 300 MB worst case); redraw at a fixed 30 fps even for 10 fps GIFs, also when hidden | `AnimationFramePlan`: ≤ 40 MB and ≤ 150 frames (frames dropped evenly, delays merged so the loop keeps its length), decoded eagerly off-main; redraw at the GIF's shortest frame delay (≥ 1/30 s); paused when hidden or away |
| Focus timer | 1 Hz `Timer` while running, visible or not | 1 Hz (aligned, tolerance 0.1 s) only while visible; otherwise one timer at the phase end so the notification is still on time |
| Pixel pet | 1 Hz while its view existed (also when hidden), holding stats demand | 1 Hz aligned to whole seconds only while visible; releases stats/music demand while hidden |
| Weather | `Task.sleep(15 min)` doesn't advance during system sleep: up to 15 min of stale forecast after wake | refreshes on return from away when older than 15 min (service cache prevents double fetches); `report` assigned only on change |

`WidgetActivity` is a main-actor mirror of `ActivityMonitor.shared` that publishes only on change, so
observing it costs nothing in steady state.

## Per-widget settings, hourly day/night, calendar times (2026-12-05)

Research (inspiration only, no code copied):
- Apple WidgetKit `AppIntentConfiguration`: every placed widget has its own configuration whose
  parameters start from defaults; same model here (instance → extension-wide → manifest default).
- KDE Plasma applets (GPL, ideas only): per-applet config groups that fall back to global defaults.
- leits/MeetingBar (Apache-2.0), `StatusBarPresentation.swift`: a pure, testable presentation policy
  with a threshold below which the time until an event is shown instead of its start time.
- Open-Meteo docs: hourly `is_day` (0/1) alongside `current.is_day`.

What changed:
- `BuiltinWidgetSettings` (HarborCore) resolves every built-in setting for one instance:
  `WidgetInstance.configuration` → extension-wide settings → manifest default. Numbers given as text are
  accepted, invalid focus lengths fall back to the default. Widgets read it via
  `WidgetContext.builtinSettings`.
- Weather: models are keyed by `WeatherQuery` (city normalised, case-insensitive, + unit), so two
  widgets with different cities/units each have their own forecast; widgets with the same query share
  one model. Models count visible widgets (`appear`/`disappear`) and idle ones are dropped.
- Focus timer and pet: widgets without overrides share the extension-wide timer/pet (storage keys
  unchanged). A widget that overrides a focus length or the pet name gets its own timer/pet, stored
  under `focusTimer.state.<instanceID>` / `pet.state.<instanceID>`.
- GIF: the instance's GIF setting (else the extension default) is used; changing it in the pop-over
  replaces an image picked with "Choose Image…".
- Changing an extension-wide setting rebuilds the extension's widgets (`reloadWidgets`) so instances
  without overrides follow it.
- `WidgetStylePopover` shows only the settings the built-in widget reads
  (`BuiltinWidget.settingKeys` / `WidgetConfigFields.fields`), shows the inherited value until the
  widget has its own, writes overrides with `DockEditor.setWidgetConfiguration(id:key:value:)` and has a
  reset button per row. Text is committed on Return or when the pop-over closes, not per keystroke.
  Third-party extensions still get every manifest setting.
- Hourly `is_day` is decoded tolerantly (missing/null/short arrays, 0/1, 1.0/0.0, true/false; a wrong
  type leaves it nil instead of failing the forecast) into `WeatherReport.Hour.isDaylight`.
- Calendar: `CalendarTileModel.eventTimeText` (clock time, 24-hour aware; "in N min" within 10 min;
  "Now"; "All day") and `eventLine` ("10:30 Design review"). The spoken summary says "at 14:30".

Risks: the per-instance timer/pet state of a removed widget stays in extension storage (small).
`onChange(of:_:)` two-argument form (macOS 14) is used for the GIF path.
