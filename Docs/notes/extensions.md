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
