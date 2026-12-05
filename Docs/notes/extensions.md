# Extensions: research, decisions, risks (worker 3)

## Research (inspiration only; no GPL code copied)
- **SwiftBar** (MIT, /tmp/ref/SwiftBar `MenuBar/MenuLineParameters.swift`): `title | key=value` lines,
  `---` header/body split, `--` submenus, quoted values. Harbor's `ScriptOutputParser` is an independent
  implementation of that format plus a JSON form; params kept: sfimage, color, href, progress, value, badge.
- **Übersicht**: HTML widgets per folder → Harbor's `web` runtime, but sandboxed (folder-only file access,
  content rule list for network, postMessage bridge instead of a shell bridge).
- **Raycast** extension manifests: declarative commands + preferences → `settings` ConfigField form.
- **Claude Code hooks reference** (code.claude.com/docs/en/hooks, fetched 2026-12-04): common fields
  `session_id`, `transcript_path`, `cwd`, `hook_event_name`; Notification has `message`, `title`,
  `notification_type` (`permission_prompt`, `idle_prompt`, `elicitation_dialog`, `agent_needs_input`, …);
  Stop has `last_assistant_message`; SessionEnd has `reason`; UserPromptSubmit has `prompt`, `session_title`.
  HTTP hooks also exist (`type: "http"`), a possible future alternative to the socket script.

## Decisions
- Built-ins and folder extensions share one pipeline (`ExtensionRegistry`). Built-ins that ship enabled are
  trusted (implicit grants); opt-in built-ins adopt `HarborExtensionDefaults` and use the permission sheet.
  A built-in's state counts as "untouched" while it equals `ExtensionUserState()`.
- Services are gated by permission (`ExtensionPolicy.grants`): mediaControl→nowPlaying,
  systemStats→stats+runningApps, location→weather, calendar→calendar, accessibility→appControl.
- Config precedence: manifest defaults < extension settings < per-widget configuration.
- Script env is minimal (PATH/HOME/USER/LANG/TMPDIR/SHELL + HARBOR_*), so secrets in the user's
  environment don't leak to third-party scripts.
- Native bundles: `-undefined dynamic_lookup` against the host (`-export_dynamic`), SDK major check.
- Claude socket: Unix stream socket, mode 0600, one JSON object per connection (newline optional).
- WidgetContainer pads content by `metrics.padding`; full-bleed widgets opt out with
  `.widgetContentMarginsDisabled()` (SDK addition). Widget badges via `.widgetBadge(_)`.

## For the integrator (AppContainer / build script)
- Register built-ins: `registry.register(builtin: BuiltinWidgetsExtension())`,
  `registry.register(builtin: ClaudeStatusExtension())` (opt-in is automatic), then `await registry.discover()`.
- Set `registry.hostDelegate` (DockStore adapter: `setExtensionBadge` / `setProgress`).
- Copy `Examples/` into `Harbor.app/Contents/Resources/Examples` and set
  `registry.examplesDirectory` so the Discover tab lists them.
- Call `registry.deactivateAll()` on quit (closes the Claude socket).
- `DockItemContent` has no case for extension dock items yet; `dockItemView(for:extensionID:kind:)` is ready
  for when the lead adds e.g. `.extensionItem(extensionID:kind:)`. Until then the Claude status shows as a widget.

## Untested / risks (no macOS compiler here — only `swiftc -parse` + Linux tests of the pure logic)
- FSEvents callback bridging (`unsafeBitCast(eventPaths, to: NSArray.self)`), sockaddr_un setup, WKWebView
  `setValue(false, forKey: "drawsBackground")` (private KVC, widely used), content rule list regexes.
- `onPreferenceChange` closures may need `@Sendable`/MainActor tweaks under newer SDKs.
- Script runner: a script that backgrounds a child holding stdout keeps the read open until the child exits.
- Notifications need a real `.app` bundle (no-op under `swift run`).
- Web widgets: `fetch()` from a `file://` page to allowed hosts still needs CORS headers from the server.

## Review C (compile/self-review pass)
Read every file in HarborExtensionHost, ClaudeStatusPlugin, HarborSDK and the core Extensions folder against the
types they use (all cross-module symbols exist and are public; `.extensionItem` has no exhaustive switch here).
Fixed:
- `ScriptRunner`: `timedOut`/`errData` were captured vars mutated inside Dispatch closures (`@Sendable` in current
  SDKs → compile error); now `LockedValue` boxes.
- `WebExtension`: navigation policy uses the async `decidePolicyFor` form, so the method matches the protocol whatever
  the SDK's `@MainActor @Sendable` handler annotations are (a mismatched optional ObjC method is silently never called).
- Claude hooks JSON (`Copy Hooks JSON`): the script path is now shell-quoted; it lives under "Application Support".
Remaining risks:
- `onPreferenceChange` closures in `WidgetContainer` mutate `@State`; newer SDKs mark the closure `@Sendable`, so
  expect concurrency warnings (not errors in Swift 5 mode).
- FSEvents callback bit-casts `eventPaths` to `NSArray` (standard with `kFSEventStreamCreateFlagUseCFTypes`).
- Native bundles: unloadable only by restart; must be built with the same compiler as Harbor.
- Hook script uses `nc -U -w 1`, so each hook call can take up to ~1 s.

## Review F (pre-build compile review: ExtensionHost, ClaudeStatusPlugin, SDK, Platform minus Media/Stats/Weather/Calendar, Examples)
Read every file against the cross-module symbols it uses (names, labels, optionality, async/throws, access, isolation).
Fixed:
- `WidgetContext` is now `@MainActor`: `configuration(_:)` called the main-actor `ExtensionContext.setting(_:)` from a
  nonisolated struct method (an error even in Swift 5 mode; verified with the Linux toolchain). Extensions of
  `WidgetContext` (HarborWidgets' `string`/`bool`/`double`) inherit the isolation; all callers are views or extensions.
- `ExtensionIcon`: the gradient's colour array mixed `Color` and `RGBAColor` (type error); second stop is now `Color(rgba:)`.
- `WidgetContainer`: the phase overlay property was named `overlay`, same base name as `View.overlay(...)`; renamed
  `phaseOverlay` to avoid an ambiguous-member lookup.
- `ScreenDisplayService`: explicit `import ApplicationServices` for `CGDisplayCreateUUIDFromDisplayID` (ColorSync).
- `Examples/hello-native/Package.swift`: path dependency is now `.package(name: "Harbor", path: "../..")`, otherwise
  `.product(package: "Harbor")` doesn't match the path identity (the clone folder name).
Checked and left as is: FSEvents callback/flags, `sockaddr_un` + `bind`/`accept`/`read`, `@_silgen_name`
`_AXUIElementGetWindow`, AX C calls, ScreenCaptureKit (macOS 14 APIs), WebKit async `decidePolicyFor`, content rule
store, `HarborExtensionPrincipal` ObjC interop, SMAppService, os.Logger, UserNotifications, settings/permission views.
Remaining risks (warnings expected, not errors, in Swift 5 mode):
- `onPreferenceChange` closures (`@Sendable` in newer SDKs) mutate `@State` in `WidgetContainer`.
- Sendable-capture warnings in Dispatch/Task closures (ScriptRunner, WindowService, UnixSocketServer, Notification
  observers); `Task.detached` capturing `ExtensionScanner`.
- `UnixSocketServer.onLine` / `ScriptWidgetModel` runner closures are formed on the main actor and inferred main-actor
  isolated but are only used to hop (`Task { @MainActor … }`) or awaited from the main actor.

## Design fidelity (canvas boards 7 "Extensions" and 8 "Extension SDK" vs code)
Differences found when comparing the approved canvas with the code, and what was done about each.

Extensions board (gallery, installed list, permission sheet, row states):
| # | Canvas | Code before | Status |
|---|---|---|---|
| E1 | Tabs in order Discover · Installed · Updates, Updates carries a red count badge | Installed · Discover · Updates segmented picker, "Updates (n)" text | fixed: custom segmented bar, red badge, Discover first |
| E2 | Banner: "MAKE YOUR OWN" / "A folder, a manifest and one SwiftUI view" / "…Harbor reloads it live.", gold highlight, "Read the SDK" pill bottom-right, 150 pt tall | different copy, two bordered buttons, plain gradient | fixed (the folder button stays in the Installed footer) |
| E3 | "Popular" grid of cards: 48 pt icon, name, two-line description, kind label (Widget / Stack / Tool), Get (blue) or Open (grey) capsule | list rows titled "Examples", runtime + widget count, "Installed" text | fixed: adaptive grid of cards; kind from new `ExtensionManifest.galleryKind` |
| E4 | Permission sheet subtitle "author · version · kind" | "author · version · runtime" | fixed |
| E5 | Each permission has its own icon colour (clipboard blue, accessibility indigo, files orange, screen pink, socket green, notifications red), no risk label | colour by risk + "Low risk/Personal data/Powerful" label | fixed: `ExtensionPermission.tint`; risk still orders rows (most powerful first) and is kept in the accessibility label |
| E6 | Extension with no permissions shows a row "Nothing extra · Runs entirely offline." | plain sentence | fixed |
| E7 | Buttons 32 pt tall "Don't Allow" / "Allow and Install" | regular-size buttons | fixed (`.controlSize(.large)`) |
| E8 | Installed rows: pill "Installed / Update / Error / Disabled" (sentence case, 10.5 pt bold, radius 6) | "ON / OFF / UPDATE 1.3 …" upper-cased | fixed: `ExtensionStatus.pillTitle` + `pillTone` |
| E9 | Row note per state: "author · version" / "Built in · summary" / "Version 1.2 → 1.3 · summary" / error text / "Turned off by you…" | summary · runtime · version for everything | fixed: `ExtensionRowNote` (pure, tested). Disabled copy says tiles show as off (the canvas says "hidden from every Space", which the dock doesn't do) |
| E10 | One action button per row: Update (blue), Retry (red tint), Enable (grey), Open (grey); no switch | switch + chevron on every row | fixed: `ExtensionStatus.rowAction`; the switch moved to the detail page only; row tap opens details |
| E11 | Disabled rows at 70 % opacity | 60 % | fixed |
| E12 | Error note "Stopped responding 3 times, so Harbor turned it off" | no crash counting | fixed: `ExtensionFailurePolicy` (3 in 5 min), pill Error, status "Stopped responding 3×", row action Re-enable |

SDK board (manifest, protocol, sizes, lifecycle, developer mode):
| # | Canvas | Code before | Status |
|---|---|---|---|
| S1 | manifest `"kind": "stack"` | no field | fixed: optional `kind` (`widget`, `stack`, `tool`) |
| S2 | manifest `"minHarbor": "0.3"` | only `minHarborVersion` | fixed: alias accepted when decoding |
| S3 | top-level `"sizes"` and `"refresh": {"every": 2}` without a `widgets` array | `widgets[]` required | fixed: shorthand synthesises one widget `main` |
| S4 | no `runtime` (inferred) | `runtime` required | fixed: inferred from `entry` (`.html` → web, `.sh/.py/.js/.rb/…` → script, else native) |
| S5 | setting `"type": "int"` | only `number` | fixed: aliases `int`, `integer`, `double` → number, `bool`/`boolean` → toggle, `string` → text |
| S6 | protocol `init(context:)`, `load() async throws -> TileState`, `tile(size:state:)` | `activate` + `makeWidgetView` + `.widgetPhase` | partly: kept the existing API (used by built-ins), added `TileSize`/`TileState` aliases and `WidgetLoader`, a view that runs an async load and reports placeholder → loading → ready/empty/error itself |
| S7 | `onTap`, `onDrop(urls)` | dock items have `performDockItemAction`; no drop hook | fixed (2026-12-05): `handleTap`/`handleDrop`/`acceptsDrop` in the SDK, manifest `actions` for scripts, `harbor.onTap`/`onDrop` for web; the dock routes widget/extension-item taps and drops to the registry |
| S8 | Sizes S/M/L = 1/2/3 cells, radius 25 % of height; "unsupported sizes fall back to the nearest one the manifest lists" | metrics match; no fallback helper | fixed: `WidgetContribution.nearestSupportedSize(to:)`, applied by `WidgetCatalogEntry.makeItem(size:)`; resizing in edit mode (dock UI, outside this module) should use it too |
| S9 | Placeholder = host-drawn skeleton (square + three bars) | redacted content + shimmer | fixed: skeleton for the `.placeholder` phase (gallery previews still use redaction) |
| S10 | Loading = spinner + "Loading …" text, content hidden | content dimmed to 55 % + spinner | fixed |
| S11 | Empty = grey icon left of the message | icon above message | fixed for M/L (S stays stacked: no room) |
| S12 | Error = red triangle, "Couldn't load" + reason, Retry capsule on the right | orange icon, message, Retry below | fixed for M/L (S stacked) |
| S13 | Developer mode label "Reload extensions when files change"; dev tiles carry a blue DEV tag | longer label, no tag | fixed (tag on folder extensions while developer mode is on) |
| S14 | Reload toast "Reloaded X in 0.9 s", DEV tag opens a log panel, `harbor dev` CLI, keep last good build | none | partly: toast HUD near the dock (`ExtensionToastController`) and a Log panel on the detail page (not opened from the DEV tag yet); no "keep last good build" (native bundles can't be swapped without restart). CLI added 2026-12-05: `harbor new/validate/run-script/install/reload/dev` (HarborCLI) |
| S15 | Folder `~/Library/Harbor/Extensions/*.harborext` built with `swift build` | `~/Library/Application Support/Harbor/Extensions/<folder>`; native = prebuilt `.bundle` | left: documented the difference in EXTENSIONS.md |
| S16 | (found while testing) SwiftBar `----` (second-level submenu) lines were not flattened | — | fixed in `ScriptOutputParser` |
| S17 | (found while testing) script output cut at 64 KB mid-character fell back to Latin-1 for the whole text | — | fixed: `ScriptOutputParser.decodeText` trims a split UTF-8 tail first |

Also noticed: on Linux Foundation `JSONSerialization` turns JSON booleans into numbers, so a script printing
`"title": true` shows "1" there and "true" on macOS (`JSONValue(any:)`); harmless, not covered by tests.

## Review M (pre-build compile review after the design-fidelity pass: ExtensionHost, SDK, ClaudeStatusPlugin, Examples)
Read every file again, focusing on the new/rewritten views (`WidgetHostView` lifecycle tiles, `ExtensionsSettingsView`
tabs/banner/cards/rows, `PermissionSheet`, `ExtensionVisuals`), `WidgetLoader`, the `TileSize`/`TileState` aliases and
the manifest short form, and checked each cross-module symbol (`ExtensionPresentation` pills/row actions/notes/tints,
`galleryKind`, `nearestSupportedSize`, `DiscoveredExtension.isLoadable`, `WidgetMetrics.padding/innerCornerRadius`,
`WidgetToneBackground`, `ExtensionRecord.isTrustedBuiltin`).
Fixed:
- `WidgetLoader` doc example passed a plain value to `load:` (which wants a `WidgetLoadResult`); it now uses `loadValue:`.
Checked and left as is (stand-ins type-checked with the Linux toolchain where useful):
- `WidgetLoader` inits: `id: AnyHashable = 0`, `loadValue` → `load` delegation, and the EXTENSIONS.md multi-statement
  `load:` closure returning `.empty(…)`/`.value(items)` all infer `Value`; `.task(id:)` with `AnyHashable` is fine.
- `TileSize`/`TileState` don't collide with anything in any module.
- `canRetry ? { Task { … } } : nil` for an `(() -> Void)?` parameter type-checks.
- Views with `@State private var x: T?` / `@Environment private var` built from another file (e.g. `ClaudeSetupView`,
  `ScriptWidgetView`) keep an internal memberwise init.
- `ExtensionRuntime.displayName`, `ExtensionPermission.explanation`, `Risk.color/label`, `ExtensionPillTone.colors` are
  host-internal extensions with no public twin in HarborCore/HarborDesign (no ambiguity); HarborUI's own `StatusPill`
  is internal to HarborUI.
- `onPreferenceChange` mutating `@State` from a `@Sendable` closure is a warning in Swift 5 mode (verified with a
  `@preconcurrency @MainActor` stand-in).
- hello-native still matches the SDK (`HarborExtensionPrincipal`, `WidgetContext.configuration`, `widgetText/widgetRounded`,
  `intValue`); all example manifests (incl. hello-native's new `"kind": "widget"`) pass `ExtensionExamplesTests`.
Behaviour note (not a compile issue): `WidgetLoader` sets `.loading` on every re-run, so a widget whose `id` changes
hides its last value behind the spinner until the new load finishes. (Fixed later: stale-while-revalidate, below.)

## Health: failure tracking, Safe Mode, developer log and toast (worker Q)

Research (2026-12-04):
- **VS Code** (MIT), `src/vs/workbench/services/extensions/common/abstractExtensionService.ts`,
  `ExtensionHostCrashTracker`: a sliding window of crash timestamps, `_TIME_LIMIT = 5 min`, `_CRASH_LIMIT = 3`,
  then "Extension host terminated unexpectedly 3 times within the last 5 minutes" and no more auto-restarts.
  Harbor's `ExtensionFailurePolicy` uses the same numbers, per extension instead of per host, persisted in
  `ExtensionUserState.recentFailures` (independent implementation, no code copied).
- **SwiftBar** (MIT, `SwiftBar/Plugin/PluginDebugInfo.swift`): per-plug-in debug events (content updates, errors,
  refreshes) with Clear, only recorded in debug mode and unbounded. Harbor's `ExtensionLogBuffer` is a bounded ring
  buffer (500 lines, 2 000 chars per line) recorded always, shown in developer mode or when it has lines.
- **Übersicht** (GPL-3, ideas only): widget errors are rendered in the widget and sent to `console.error`.
  Harbor keeps errors in the tile (host-drawn error phase) and forwards the page's console to the log panel.
- **Safe Mode**: Mac Safe Boot (hold ⇧) and Firefox's troubleshoot mode (hold a modifier at launch) → ⇧ at launch.
  Crash-loop detection reuses the crash watchdog's `running.marker`; a new `crash-count` file counts consecutive
  unclean exits and resets after 2 minutes of uptime, a clean exit, or Restart Normally.

Decisions:
- Only folder extensions are tracked and paused; built-ins are part of Harbor.
- Counted: activation throws, script timeout, script launch failure or non-zero exit with empty stdout, WebKit
  content-process termination (`webViewWebContentProcessDidTerminate`, the page is reloaded). Not counted: a script's
  own `{"error": …}`, output parse errors, web `harbor.error(…)`.
- Developer mode logs failures but never auto-disables (editing a broken extension shouldn't switch it off).
- Auto-disable writes `isEnabled = false, stoppedResponding = true`; the resolver maps that to
  `.error("Stopped responding 3×")` (no new `ExtensionStatus` case, so no exhaustive switch breaks). Any user
  toggle or Re-enable clears the flag (`ExtensionFailurePolicy.userSetEnabled` / `reenabled`).
- Safe Mode is session-only (`ExtensionRegistry.enterSafeMode`/`exitSafeMode`, `safeModeReason`); paused extensions
  report `.disabled` with the note "Paused for Safe Mode…" and no row action. "Restart Normally" resumes extensions
  in place (no relaunch) and resets the crash count via `registry.safeModeEnded`.
- Failure/log reporting goes through a host-internal `ExtensionMonitor` set on `ScriptExtension`/`WebExtension`
  (`MonitoredExtension`), so `ExtensionContext` (HarborSDK) is unchanged. Native extensions' `context.logger` output
  reaches the panel through `ScopedLogger`'s tap.
- New public API is additive: `ExtensionUserState.recentFailures/stoppedResponding` (defaulted init params,
  tolerant decoding), `ExtensionRowAction.reenable`, `ExtensionStatus.rowAction(…stoppedResponding:pausedBySafeMode:)`,
  `WebBridgeMessage.console`, `ExtensionRecord.isPausedBySafeMode/stoppedResponding`, `ExtensionRegistry.diagnostics/
  safeModeReason/safeModeEnded/enterSafeMode/exitSafeMode/reenable`, `ExtensionLogPanel`, `ExtensionToastView`,
  `WidgetLoadState`. Two enum cases were added (`ExtensionRowAction.reenable`, `WebBridgeMessage.console`); their
  only exhaustive switches are in HarborExtensionHost and were updated.
- `WidgetLoader` now runs on `WidgetLoadState` (HarborCore, tested): stale-while-revalidate, a cancelled load
  restores the previous phase, a failed revalidation shows the error but keeps the value underneath.

Untested / risks:
- The toast panel is positioned from the active Space's metrics on `NSScreen.main`, not from the dock window's real
  frame; with per-display Spaces it may sit at the wrong height on other displays.
- `NSEvent.modifierFlags` at `applicationDidFinishLaunching` reflects keys held during launch on macOS; if Harbor is
  started by launchd at login no key is held (expected).
- The console bridge wraps `console.*` before page scripts run (`atDocumentStart`); pages that replace `console`
  themselves bypass it.

## Status pills from script and web extensions (2026-12-04)

Research (GitHub, before implementing):
- SwiftBar (MIT, github.com/swiftbar/SwiftBar) and xbar/BitBar (MIT): plug-ins can only change their own menu bar
  item; there is no "decorate another app" output. Ideas taken: keep the script contract declarative (state in the
  output, re-sent every run) instead of imperative commands, and tolerate unknown keys.
- Übersicht (GPL-3.0, ideas only): widgets talk to the host only through the returned output / a small command
  bridge. Same shape as `window.harbor`.
- VS Code `StatusBarItem` (MIT): text + optional icon + a small set of semantic background colours
  (`warningBackground`, `errorBackground`) rather than arbitrary colours. That is why pills take a `tone`, not a hex colour.

Decisions:
- Script JSON gets a `status` key (object or array, max 8 per run; `statuses` accepted as an alias). Each entry needs
  `app` (aliases `bundleID`, `bundleId`, `bundle_id`); text/tone/symbol go through the existing tolerant
  `AppStatus.parse`. No text and no symbol, or `"clear": true`, clears. Duplicate apps: the last entry wins.
  SwiftBar text output has no status syntax (keeps that format compatible with existing plug-ins).
- Status-only output does not count as content: the tile still shows "No output". Print a title too.
- Web: `harbor.setStatus(status, bundleID)` posts `{type: "setStatus", value, bundleID}`; `value` is a string,
  `{text, tone, symbol}` or null. A missing/blank bundle id drops the message (a pill must belong to an app).
- No new permission: badges and progress rings on app icons are not gated either, and pills are visible, harmless
  and cleared on quit. Pills persist until cleared; the registry does not yet clear an extension's pills when it is
  turned off (follow-up: track pills per extension id in `ExtensionRegistry.setStatus`).
- Parsing is pure HarborCore (`ScriptStatusUpdate.parseList`, `WebBridgeMessage.setStatus`), tested in
  `ExtensionStatusBridgeTests`. Examples: `uptime` (warning pill on Activity Monitor while busy), `world-clock`
  (optional "first city's time" pill on the Clock app, `clockPill` setting).

## Performance review (2026-12-04)

See [platform.md → Performance review](platform.md#performance-review-2026-12-04) for the shared policy.

| Where | Before | After |
|---|---|---|
| `ScriptWidgetModel` | spawned the script every `refreshInterval` (≥ 1 s) while any view existed, also with the dock hidden or the screen locked; every run reassigned `output`/`phase` (widget invalidated even for identical output) | timer only while a dock is on screen (`PollPolicy`, `.pause`) with 10 % tolerance; stale widgets refresh at once on return; `output`/`phase` assigned only on change |
| Claude `StatusDot` | `repeatForever` pulse started in `onAppear`: re-rendered at display rate, kept running when the session went idle (only `onAppear` started it) and while the dock was hidden | `TimelineView(.animation(minimumInterval: 1/20, paused:))`: pulses only while working, motion allowed and the dock on screen |
| `ClaudeSessionsModel` | 30 s prune timer forever; `state.prune` reassigned `@Published state` every time (whole widget + dock tile invalidated every 30 s) | prune timer (tolerance 5 s) only while sessions exist; assigns only when pruning changed something |

Not changed (noted): the placeholder `Shimmer` (WidgetHostView) still uses `repeatForever` (short-lived,
placeholder only); web widgets' JS timers keep running while the dock is hidden (WebKit throttles occluded
windows, but a `visibilitychange` bridge would be better); `ScriptExtension.models` keeps a model per
widget instance ever shown until the extension deactivates.

## Security review (2026-12-04)

Threat model: Harbor is unsandboxed, starts at login and runs as the user. Attackers considered: a malicious or
compromised extension (downloaded folder, gallery example tampered with), a web page an extension loads, another
local process or user talking to the Claude socket, and a crafted settings/preset file the user is tricked into
importing. Out of scope: an attacker who already runs code as the user (they can edit settings.json directly).

| # | Threat | Finding | Fix | Residual risk |
|---|---|---|---|---|
| 1 | Web widget reaches hosts it wasn't granted | The content rule list used `^(https?\|wss?)://…([:/]\|$)`; WebKit's `url-filter` has no `\|`, so compiling failed, `compileRules` returned nil and the page loaded **with no blocking at all** | `WebContentRules.json` (HarborCore, tested): one rule per scheme, `host(:port)?/` tail (also stops `host:x@evil` userinfo tricks); compile failure now throws in `activate` (fail closed) | Filters were checked with NSRegularExpression on Linux, not compiled by WebKit here; verify on macOS that `WKContentRuleListStore` accepts them |
| 2 | WebRTC bypasses the rule list (STUN/TURN to any host) | `RTCPeerConnection` was available | Removed from `window` (main frame and same-folder subframes) at document start | A page could still obtain one from a frame WebKit doesn't run user scripts in (e.g. `about:blank` iframes); private `peerConnectionEnabled` preference not used |
| 3 | Bridge abuse (huge or endless messages, spoofing from frames) | No size/rate limits; any frame could post | `WebBridgeMessage.parse` drops messages > 64 KB and clips strings; coordinator accepts main-frame messages only, 100/s (burst 200); `openURL` 6/min | Storage stays capped at 1 MB by `FileKeyValueStore` |
| 4 | Invalid network hosts in manifests (`https://x/`, `a.com/\|.*`) | Accepted, interpolated into the rule regex | `HostPattern.isValid`; invalid hosts are manifest errors | — |
| 5 | Grants that outlive the manifest | `ExtensionContext.grantedPermissions` was the raw stored set | `ExtensionPolicy.declaredGrants` (intersection with the manifest) | — |
| 6 | Notifications from an opt-in built-in without consent | Any built-in could post | Only trusted (enabled-by-default) built-ins, or extensions that declare *and* were granted `notifications` | — |
| 7 | Path traversal / symlink escape on install, uninstall, web `file://` | `folderName(for:)` could yield `.`/`..`-like names; symlinks inside a folder were copied/served; uninstall would trash any folder recorded | `safeFolderName`; `escapingSymlinks` makes a folder with an outward link a load error (scanner) and is re-checked after copying; uninstall/install only touch direct children of the Extensions folder; manifests > 256 KB rejected; `entry` with `\`, `~`, NUL refused | Hard links can't be detected; WebKit's own sandbox extension is the backstop for web reads |
| 8 | Script runaway (output flood, orphaned children, hangs) | Unbounded `readDataToEndOfFile`; SIGTERM to the script only, so `sleep 999 &` kept the pipe (and the run) open until it exited | 256 KB stdout / 64 KB stderr caps; SIGTERM then SIGKILL to the script's **process group** on timeout/overflow, SIGKILL to the group when the script exits | Relies on Foundation's `Process` starting the child in its own group (checked: pgid == pid with swift-corelibs-foundation on Linux; verify with NSTask on macOS). If not, only the script is signalled. A child that calls `setsid` escapes |
| 9 | Script argument/env injection | None found: no arguments, entry resolved inside the folder, env allow-list (PATH, HOME, USER, LANG, LC_ALL, TMPDIR, SHELL + HARBOR_*) | — | `runScript` = the user's full rights; `network`/`fileRead` are declarations for scripts (documented) |
| 10 | Native bundle runs arbitrary code in Harbor | Loaded anything named `.bundle` | `BundleTrust`: quarantined bundles refused until the user allows them (`allowDownloadedBundle`, removes the xattr); missing/invalid code signature refused (`SecStaticCodeCheckValidity`, strict, nested, all archs); manifest warning "runs with full rights" | Ad-hoc signatures prove integrity, not identity. **UI follow-up (Views, not this pass):** show the native warning in `PermissionSheet` and an "Allow Downloaded Bundle…" confirmation calling `allowDownloadedBundle` when `needsDownloadApproval` is true |
| 11 | Claude socket: other users, races, floods | `chmod` after `bind` (window with umask mode); `unlink` of whatever was at the path; unbounded concurrent readers; 1 MB per connection; no event limit | umask 077 around `bind`; replace only an existing *socket*; folder must be ours and not group/other-writable; `getpeereid` same-uid check; 8 concurrent connections, 3 s deadline, 256 KB, 50 events/s (burst 100); `FD_CLOEXEC`; hook payload strings ≤ 4 KB, session ids ≤ 128, ≤ 64 tracked sessions | A same-user process can still post fake events (same trust as the user) |
| 12 | Hook script generation | Socket path interpolated in a double-quoted shell string | Single-quoted literal | — |
| 13 | `defaults` / `killall` / `osascript` | Checked: all `ProcessRunner` calls pass argument arrays with constant scripts; the crash watchdog passes values positionally (`$1`, `$2`) | — | — |
| 14 | Settings/preset import | Presets already capped (2 MB). `SettingsArchive.decode` had no cap, crashed on a backup with no Spaces (`spaces[0]`), and restored **extension permission grants** | 8 MB cap, error instead of crash, grants dropped unless `keepExtensionGrants` | `PresetFilePanels` (HarborUI) still reads the whole file before the size check |
| 15 | Secrets in plain JSON / logs / backups | `secret` settings were stored in settings.json like any other | `KeychainSecretStore` (Security framework, generic passwords, service `app.harbor.extension-secrets`); registry splits/merges (`ExtensionSecrets`, tested), migrates old plain values on first use, deletes on uninstall | Per-widget configuration (`WidgetStylePopover`, HarborUI) still stores a `secret` typed there in the layout JSON; secrets reach scripts via `HARBOR_CONFIG_JSON` (visible to same-user `ps -E`) |

Tests: `ExtensionSecurityTests` (paths, symlinks, host patterns, rule regexes, bridge limits, token bucket,
secrets split/merge, socket input bounds, settings import). Stubs: new `Security` stub module; `getpeereid` in the
Darwin stub. Process-group behaviour was exercised on Linux with a scratch harness (flood → truncated at 256 KB in
ms; `trap '' TERM` + background `sleep` → both killed 1 s after the timeout).

## Interaction hooks and the `harbor` CLI (2026-12-05)

Research (GitHub, before implementing; ideas only unless noted):
- **SwiftBar** (MIT, github.com/swiftbar/SwiftBar, `MenuBar/MenuLineParameters.swift`, `MenuBarItem.performItemAction`):
  `bash=`/`shell=` + `param1…N` (sorted with `localizedStandardCompare`), `terminal=`, `refresh=true`, `href=`; a line can
  both open a link and run a command. Harbor keeps the parameter names so existing plug-in lines work, sorts params
  numerically, ignores `terminal=` (never opens Terminal), and runs either the action or the link (action first).
  SwiftBar runs `bash` through `/bin/bash -c` with quoting; Harbor never uses a shell (argument array).
- **xbar/BitBar** (MIT): same `bash=`/`paramN` vocabulary; `shell=` alias.
- **Raycast** (MIT, github.com/raycast/extensions `docs/information/developer-tools/cli.md`): `ray develop` = import the
  extension, auto-reload on save, logs in the terminal, keep the last good build; `ray lint`/`build`. Mapped to
  `harbor dev` (install + reload on change), `harbor validate`, `harbor run-script` (output and stderr in the terminal).
- **Übersicht** (GPL-3, ideas only): widgets react to clicks in their own DOM and call back into the host with
  `run(command)`. Harbor's web pages get `harbor.onTap`/`onDrop` and no command execution at all.

Decisions:
- One manifest key for all runtimes: `"actions": {"onTap", "onDrop", "refresh"}`. Scripts give a command (program
  inside the folder + arguments, shell-like splitting, no shell); web/native give `true`. `"onDrop"` present is
  what turns on the dock's drop target (`ExtensionManifest.acceptsDrops`), so tiles that ignore files don't glow.
- Tap precedence for scripts (`ScriptInteraction.tap`): line `bash=` → line `href` → widget `bash=` → widget `href`
  → manifest `onTap`. Dropped paths are appended as arguments (max 256, absolute, NUL-free). Hooks get
  `HARBOR_EVENT` (+ `HARBOR_DROPPED_COUNT`), run like refreshes, require the `runScript` grant, re-run the widget
  afterwards (`"refresh": false` to skip), and never count towards "Stopped responding" (they are user-initiated).
- `bash=` may name an absolute program (`/usr/bin/open …`), since the script itself already runs with the user's
  rights; manifest hooks must stay in the folder so `harbor validate` can check them.
- SDK: `handleTap(kind:context:)`, `handleDrop(urls:kind:context:) -> Bool`, `acceptsDrop(kind:)` with defaults;
  `InteractionContext` (item id, widget instance or nil, extension context). The default `handleTap` calls
  `performDockItemAction` for dock items, and `ExtensionRegistry.performDockItemAction` now calls `handleTap`, so
  existing dock items behave as before. `SimpleExtension` has `open` overrides of the three.
- Web: page clicks fire `onTap` listeners in the bridge script (no round trip); the host sends `{type: "tap"}` for
  Return/VoiceOver and `{type: "drop", paths, names}` through `window.harbor._event(JSON)` (`WebBridgeEvent`).
  With `"onDrop": true` the WKWebView unregisters its drag types so the drop reaches the dock's SwiftUI handler;
  without it pages keep native HTML5 drops.
- Dock (HarborUI, minimal): `activate` on a `.widget` calls `registry.handleTap(for:)`; `FileDropModifier` accepts
  file drops on `.widget`/`.extensionItem` when `registry.acceptsDrop(for:)` and not editing.
- `ScriptRunner` moved to HarborCore (public, `arguments:`, `exitStatus`, `runSync`) so the CLI runs scripts exactly
  like the app; `ExtensionFolderInstaller` is shared by `ExtensionRegistry.install` and `harbor install`.
- CLI product is `harbor-cli`, installed as `harbor` by a symlink: a SwiftPM product named `harbor` would write
  `.build/…/harbor`, the same file as `Harbor` on case-insensitive APFS. `harbor reload` posts the distributed
  notification `app.harbor.reload-extension` (object = id or `*`, no userInfo); the registry observes it only in
  developer mode and only reloads (rescanning first for an id it doesn't know yet). `harbor dev` polls mtimes (works on
  Linux; no FSEvents dependency).
- Examples: `drop-zip` (new: drop → zip into Downloads, tap → reveal), `battery`'s settings line now uses
  `bash=/usr/bin/open param1=x-apple.systempreferences:…` (its old `href` was refused: `openURL` only allows
  http/https/mailto), `world-clock` toggles 12/24-hour time with `harbor.onTap`.

Untested / risks (no Mac here: Linux tests + stub type-check only):
- SwiftUI gesture precedence: views with their own `onTapGesture` (script tiles, built-in widgets) win over the
  dock tile's tap, so `registry.handleTap` reaches a widget only when its view doesn't handle the click, or from
  Return/VoiceOver. Script tiles route their own taps to the same hook logic.
- `WKWebView.unregisterDraggedTypes()` is assumed to let the drag fall through to the SwiftUI `onDrop` on the
  hosting view; verify on macOS that the tile highlights and receives the drop.
- Distributed notifications are delivered to the app's main queue only while it runs; `harbor reload` can't tell
  whether Harbor received it (it prints a hint about developer mode instead).
- `harbor dev` re-copies the whole folder on each change (fine for small extensions; `.build` is ignored by the
  watcher but still copied for native templates).
