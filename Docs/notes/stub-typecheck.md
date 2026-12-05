# Stub type-check (Linux)

`scripts/stub-typecheck.sh` type-checks **every** Harbor module on Linux (Swift 6.0.3) against
hand-written stand-ins for Apple's SDK modules in [`stubs/`](../../stubs/README.md). It turns
the ad-hoc "review against small stand-in modules" technique (which found the
`Combine.Subscription` and MacTypes `Rect` clashes) into one repeatable command.

```sh
. /root/swiftenv.sh
scripts/stub-typecheck.sh                 # HarborApp and everything it depends on
scripts/stub-typecheck.sh HarborUI        # one target (and its dependencies)
KEEP_WARNINGS=1 scripts/stub-typecheck.sh # also print warnings
STUB_TYPECHECK_STRICT=1 KEEP_WARNINGS=1 scripts/stub-typecheck.sh   # + complete concurrency checking (advisory)
scripts/linux-check.sh                    # unchanged: HarborCore build + 323 tests, syntax check of the rest
```

Status (2026-12-04): **all 9 targets type-check** — HarborCore, HarborSDK, HarborPlatform,
HarborDesign, HarborWidgets, HarborExtensionHost, ClaudeStatusPlugin, HarborUI, HarborApp.

## How it works

1. Generates `$TMPDIR/harbor-stub-typecheck-*/Package.swift` (tools 5.10, Swift 5 mode, like
   the real package). Stub modules are targets; each Harbor target depends on its real
   Harbor dependencies **plus all stub modules**, mirroring `Package.swift`'s graph.
2. Mirrors `Sources/*` file by file as symlinks. A few files are copied with mechanical
   rewrites, because Linux can't express them:
   - `#if os(macOS)` → `#if true` (otherwise Linux silently skips those files: EventKit,
     weather, SMC, stats, now-playing);
   - `#if compiler(>=6.1…6.9)` → `#if true` (Xcode 26 ships Swift 6.2; without this the Liquid
     Glass path in `GlassBackground` would be skipped);
   - `import IOKit.ps` → `import IOKit_ps` (SwiftPM can't build clang-style submodules);
   - `@objc` removed and `#selector(f)` → `Selector(_stubSelectorCheck { _ = f })` (no ObjC
     interop on Linux; the method reference is still type-checked).
   Error paths are mapped back to the repository. `canImport(Darwin)` is true (the stub
   module is visible), as on macOS.
3. Every file implicitly imports `DarwinFoundationShim` (`-Xfrontend -import-module`), the way
   `import Foundation` on macOS drags in CoreFoundation and MacTypes. That is what keeps the
   QuickDraw `Rect`/`Point` and similar names visible so clashes with Harbor names show up.
4. Umbrella re-exports mirror Apple's: SwiftUI → AppKit + Combine; AppKit → Foundation,
   ApplicationServices (→ CoreGraphics, CoreServices), QuartzCore; IOKit → Darwin (Mach).
   UniformTypeIdentifiers is deliberately *not* re-exported by AppKit (be strict when unsure).
5. Concurrency annotations follow the current SDK (Xcode 26, needed for `glassEffect`):
   `View`, `ViewModifier`, `ButtonStyle`, `NSViewRepresentable`, AppKit UI classes
   (`NSResponder`/`NSView`/`NSWindow`/`NSApplication`/`NSScreen`/`NSMenu`/…), WebKit classes
   and delegate protocols are `@MainActor @preconcurrency`; Button actions are
   `@MainActor () -> Void`; completion handlers are `@Sendable` where the SDK has them.
   (ObjC-imported actor annotations are implicitly `@preconcurrency` in Swift 5 mode, so
   violations of *Harbor's own* `@MainActor` types are errors, Apple's are warnings.)

Sanity checks done while building it: a misspelled SwiftUI modifier in a widget is reported;
a probe `Rect` and `Subscription` declared in HarborCore and used from HarborUI are reported
as ambiguous (the two clash classes fixed by earlier reviews).

## Limits — passing is *not* a macOS build

- **Stubs are written from memory**, not generated from the SDK. Wrong or missing overloads
  can hide errors (too permissive) or invent them (too strict). Treat a failure as "look at
  this", and a pass as "no *obvious* type errors".
- Availability is *emulated*, not checked (Linux ignores `@available(macOS …)`): stub APIs
  marked `@available(macOS 15+, *)` become a `STUB-AVAILABILITY` deprecation, Harbor's own
  `@available(macOS 15+, *)` declarations become deprecated too, and Swift doesn't report
  deprecated uses inside deprecated declarations. So the run fails when a macOS 15/26 API is
  used outside a Harbor declaration marked `@available(macOS N, *)` (the `GlassBackground`
  pattern: `if #available(macOS 26, *) { nativeGlass }` + `@available(macOS 26, *) var
  nativeGlass`). Not caught: API used directly inside an `if #available` body (false
  positive — move it into an annotated helper), the wrong version (`@available(macOS 15, *)`
  also admits macOS 26 API), and any API the stubs don't annotate. Stub
  `@available(macOS, deprecated: V)` (V < 100000) shows as a warning with `KEEP_WARNINGS=1`.
  Every run is a clean build (~40 s) so the warnings are complete.
- No ObjC semantics: `@objc` exposure, selectors' `@objc`-ness, KVO key paths, optional
  protocol requirements (modelled as defaulted requirements, so a misspelled delegate method
  is silently "satisfied"), `NSPrincipalClass`, `-export_dynamic` / `dynamic_lookup` linking.
- CF types are typealiases of their NS counterparts (`CFString == NSString`), so CF/NS
  confusion (e.g. passing an `NSString` where a `CFString` is required) is not caught.
- Darwin vs Glibc: Glibc types are always visible (Linux Foundation re-exports Glibc) and can't
  be shadowed, so BSD-only fields/types are adapters (`sun_len`, `sa_family == UInt8`,
  `socket(_:SOCK_STREAM:_)`). Struct layouts are not checked.
- `@_silgen_name` private symbols (`_AXUIElementGetWindow`), linking, resources, Info.plist,
  entitlements, code signing: out of scope.
- SwiftUI modifiers return `some View`; code that depends on concrete `ModifiedContent`
  types would differ (Harbor has none).
- Only Swift 5 language mode errors fail the run. `STUB_TYPECHECK_STRICT=1` shows ~80
  complete-checking diagnostics (Sendable captures in notification observers, `NSLock` in
  async functions in `WeatherService`/`WindowService`, `@MainActor` state mutated from
  `onPreferenceChange`'s `@Sendable` closure, …): relevant for a future Swift 6 migration only.

## Real app-code bugs found and fixed

1. `ClaudeStatusPlugin/ClaudeSessionsModel.swift` used `ObservableObject`/`@Published` with only
   `import Foundation` (+ HarborCore). Foundation does not export Combine → "cannot find type
   'ObservableObject'". Added `import Combine`.
2. `HarborUI/Dock/DockRootView.swift`: `init(..., bridge: DockHostBridge = DockHostBridge())`.
   `DockHostBridge` is `@MainActor`; default arguments are evaluated in a nonisolated context
   in Swift 5 mode → "call to main actor-isolated initializer 'init()' in a synchronous
   nonisolated context". The only caller passes a bridge; removed the default.

Earlier fixes this tool now guards against (regression probes verified):
`Subscription` → `HarborSubscription` (Combine), `Rect` → `HarborRect` (MacTypes), `Clock` →
`HarborClock` (stdlib).

Warnings worth a look on the first macOS build (not errors): `GIFWidget.load()` captures
`[weak self]` var in a detached task; `NSApp.activate(ignoringOtherApps:)` (deprecated in 14) in
`AuxiliaryWindows.present` and `GIFWidget.choose` — kept on purpose until the macOS 14
cooperative-activation replacement (`NSApp.activate()`) is verified on a Mac to still bring
Settings/the open panel forward from the accessory (LSUIElement) state.

## Stub audit (2026-12-04)

Every stub declaration Harbor uses was compared with the macOS 14/15/26 SDK signatures (names,
labels, optionality, `throws`/`async`, actor isolation, `@Sendable`, generic constraints, enum
cases, C import types). Most already matched — checked and unchanged, among others:
`NSScreen.main: NSScreen?`, `NSWorkspace.urlForApplication(withBundleIdentifier:) -> URL?`,
`AXUIElementCopyAttributeValue(_:_:_: UnsafeMutablePointer<CFTypeRef?>) -> AXError` with `String`
`kAX…` constants (`as CFString` at the call), `kAXTrustedCheckOptionPrompt: Unmanaged<CFString>`,
`SCShareableContent.excludingDesktopWindows(_:onScreenWindowsOnly:) async throws`,
`SCScreenshotManager.captureImage(contentFilter:configuration:) async throws -> CGImage`,
`CGWindowID`/`pid_t`, `CGWindowLevelForKey(.dockWindow)`, `NSWindow.Level`/`CollectionBehavior`/
`StyleMask.nonactivatingPanel`, `NSEvent.EventTypeMask`, `EKAuthorizationStatus` (`.authorized`
is a deprecated alias of `.fullAccess`), `CLAuthorizationStatus` (`Int32`), `SMAppService.Status`,
`@MainActor` on AppKit UI classes / `View` but not on `ObservableObject`, `NSWorkspace` or
`NSRunningApplication`, `onChange`/`ForEach`/`Picker`/`onDrop` constraints, FSEvents and Carbon
hot-key C signatures, Mach/IOKit types, `NSItemProvider.loadObject(ofClass:)`. ClangImporter
facts the stubs rely on: imported C/ObjC functions are `@discardableResult`; option-set
parameters named `options` default to `[]` (so `NSRunningApplication.activate()` is
`activate(options: [])` on macOS 14); nullable completion handlers default to `nil`.

Stub corrections:

| Stub | Was | Now (real SDK) |
|---|---|---|
| `CGError` (CoreGraphics) | `typealias Int32` | `enum CGError: Int32` (`.success`, `.failure`, …); `CGGetActiveDisplayList`/`CGWarpMouseCursorPosition` return it, so `== 0` would not compile |
| `CGDisplayIsBuiltin` | `-> UInt32` | `-> boolean_t` (`Int32` on arm64, `UInt32` on x86_64: compare with `!= 0` only) |
| `NSRunningApplication.ActivationOptions` | invented nested type | removed — the type is `NSApplication.ActivationOptions` |
| `NSFont.preferredFont(forTextStyle:options:)` | `[String: Any]` | `[NSFont.TextStyleOptionKey: Any]` |
| `glassEffect`, `glassEffectID`, `Glass`, `DefaultGlassEffectShape`, `GlassEffectContainer`, `GlassButtonStyle`/`.glass`, `ButtonRole.close`/`.confirm` | no availability | `@available(macOS 26, *)` |
| `Color.mix(with:by:in:)`, `Gradient.ColorSpace`, `View.tag(_:includeOptional:)` | no availability | `@available(macOS 15, *)` |
| `@available(macOS, deprecated: …)` throughout | invisible on Linux | reported with `KEEP_WARNINGS=1` |

Real app issues the audit exposed:

1. `PermissionsService.map(_: CLAuthorizationStatus)` didn't handle `.authorizedWhenInUse` — the
   status Harbor's own `requestWhenInUseAuthorization()` produces. It only worked through
   `@unknown default` + `rawValue >= 3` (and the real SDK warns "switch must be exhaustive").
   Now an explicit case; `@unknown default` returns `.unknown`. Same cleanup in the
   `EKAuthorizationStatus` map, whose comment claimed `.authorized` reaches `@unknown default`
   (it is `.fullAccess`, raw value 3).
2. Deprecated in macOS 14 (warning, see above): `NSApp.activate(ignoringOtherApps:)` ×2.
3. Checked, fine: the only macOS 26 API (`glassEffect` in `GlassBackground`) is correctly
   behind `#if compiler(>=6.2)` + `if #available(macOS 26.0, *)` + `@available(macOS 26.0, *)`;
   no macOS 15 API is used; the Optional-selection `Picker` in `BehaviourSettingsPane` already
   tags `UUID?.some(id)`, which matters on macOS 14 where `tag(_:includeOptional:)` doesn't exist.

## Maintaining

- New Apple API used in Harbor → add it to the matching stub with the SDK's real signature
  (labels, optionality, `@MainActor`, `@Sendable`), not a permissive catch-all. If it is newer
  than macOS 14, give it `@available(macOS N, *)` so the availability emulation covers it.
- New Harbor target → add it to `HARBOR=(...)` in the script (keep in sync with Package.swift).
- New Apple framework → add a `stubs/Sources/<Module>/` directory and a `STUB_DEPS` entry.

## Final review Z3

Scope: HarborExtensionHost, HarborSDK, ClaudeStatusPlugin, Examples (last ~40 commits, security
pass first), read against the real macOS SDK rather than the stubs.

Checked and correct for the real SDK: Keychain (`SecItemAdd/CopyMatching/Update/Delete` with
`[String: Any]` queries keyed by `kSec… as String`, `UnsafeMutablePointer<CFTypeRef?>`, `OSStatus`
results, `SecCopyErrorMessageString -> CFString?`); `SecStaticCodeCreateWithPath` /
`SecStaticCodeCheckValidity` (`SecCSFlags` built from the `UInt32` validity constants,
`errSecCSUnsigned` as `OSStatus`); quarantine through `URLResourceValues.quarantineProperties`
(setting nil stores NSNull, which removes the attribute); Claude socket (`umask`/`bind`/`chmod`
with `mode_t` literals, `sun_len`, `getpeereid`, `SO_NOSIGPIPE`, `SO_RCVTIMEO` with `timeval`,
two/three-argument `fcntl`); script runner (`getpgid`/`getpgrp`/`killpg`/`kill`, all via
Foundation's Darwin re-export); `WKContentRuleListStore.default().compileContentRuleList` and
`WKScriptMessage.frameInfo.isMainFrame` on the main actor. No compile errors found.

Fixes:
1. Stub: removed `kSecCSDefaultFlags: Int` — in the SDK it is the zero member of the CF_OPTIONS
   `SecCSFlags`, not an `Int` global; code that used it would have failed on a Mac. Use `[]`.
2. `BundleTrust.removeQuarantine` skips symbolic links: setting a resource value on a link acts
   on its target (possibly outside the extension folder), and a dangling link made the whole
   call throw.
3. The quarantine error tells the user to use "Allow Downloaded Bundle…", which didn't exist:
   the extension detail page now shows that button (with a confirmation that native extensions
   get full access) when `needsDownloadApproval` is true, calling `allowDownloadedBundle`.

## Final review Z1

Pre-build compile review of `HarborUI`, `HarborApp` and `HarborDesign` (focus: the last ~40
commits — keyboard focus, VoiceOver actions, Reduce Motion, status pills) against the real
macOS 14/26 SDK, not the stubs. Checked and correct as written: `onKeyPress(phases:action:)` /
`onKeyPress(keys:phases:action:)` returning `KeyPress.Result`, `KeyEquivalent` as a dictionary
key and in `switch` (`.delete`, `.deleteForward`, `.escape`), `KeyPress.modifiers`/`.characters`,
`focusable(_:)` + `focused(_:equals:)` with `FocusState<…>.Binding`, `focusEffectDisabled()`
(14), `onExitCommand(perform:)`, `accessibilityAction(_:_:)`, `accessibilityAction(named:_:)`,
`accessibilityActions { }` (13), `accessibilityElement(children:)`, `accessibilityAddTraits`
with `cond ? .isSelected : []`, `accessibilitySortPriority`, `NSAccessibility.post(element:
notification:userInfo:)` with `.announcement`/`.priority`, `NSWorkspace.accessibilityDisplay
Should…` + `accessibilityDisplayOptionsDidChangeNotification` on the workspace centre,
`NSRunningApplication.activate(options: [])`, `NSResponder.cancelOperation(_:)`,
`setAccessibilityRole(.toolbar)`, `onChange(of:initial:_:)` two-parameter forms,
`TimelineView(.animation(minimumInterval:paused:))`, `LabeledContent(_:value:)`, `glassEffect`
still guarded by `#if compiler(>=6.2)` + `#available(macOS 26.0, *)`. No macOS 15+ API is used
unguarded; the matching stubs already had the SDK's signatures, so no stub changes.

Fixes:

1. `WallpaperTintObserver.check` — the main-queue hop inside the background sample captured the
   outer closure's `weak var self` ("reference to captured var 'self' in concurrently-executing
   code", an error in Swift 6 mode); the inner closure now takes its own `[weak self]`.

Left as is: `NSApp.activate(ignoringOtherApps:)` (deprecation warning only, see above — kept until
`NSApp.activate()` is verified on a Mac to bring windows forward from the accessory state).

## Final review Z2 (HarborWidgets, HarborPlatform)

Read against the real macOS 14 / Xcode 26 SDK, not the stubs. Fix:

1. `PermissionsService.request(.accessibility)` now passes the documented key string
   `"AXTrustedCheckOptionPrompt"` instead of `kAXTrustedCheckOptionPrompt.takeUnretainedValue()`.
   The constant is an unaudited global `var` (`Unmanaged<CFString>`), so it isn't concurrency-safe and
   would break if an SDK audits it to `CFString`. The literal key compiles with either SDK shape.

Checked, no change needed: Carbon hot keys (the `@convention(c)` global handler has no captures;
`GetEventDispatcherTarget`, `EventHotKeyID`, `GetEventParameter` types), SMC (`SMCKeyData` layout,
`IOConnectCallStructMethod`, `kIOMainPortDefault`), Mach (`host_processor_info`/`vm_deallocate`,
`host_statistics64(HOST_VM_INFO64)`), `getifaddrs`/`if_data` with AF_LINK, IOPowerSources `Unmanaged`
returns, NSWorkspace sleep/wake/screens/session notifications on `NSWorkspace.shared.notificationCenter`,
distributed `com.apple.screenIsLocked`/`com.apple.Music.playerInfo`/`com.spotify.client.PlaybackStateChanged`,
AX (`AXUIElementCopyMultipleAttributeValues`, AXValue casts after a type-id check, `_AXUIElementGetWindow`),
ScreenCaptureKit (`pointPixelScale`, `SCScreenshotManager`, all macOS 14), `SMAppService`, EventKit
(`requestFullAccessToEvents`, `.fullAccess`/`.writeOnly`), CoreLocation (`authorizationStatus` instance
property), `AEDeterminePermissionToAutomateTarget`, ImageIO thumbnails, `NSAppleScript` on one serial
queue, `Process`/`Pipe` draining, `DispatchSourceTimer` with leeway, `desktopImageURL(for:)` (main actor),
`CGEventSource.secondsSinceLastEventType`, `TimelineSchedule` conformance, SwiftUI accessibility modifiers
(all macOS ≤ 14). Remaining warning only: `NSApp.activate(ignoringOtherApps:)` in `GIFModel.choose()`
(deprecated in 14; kept, because `activate()` is cooperative and may not bring the open panel forward).
