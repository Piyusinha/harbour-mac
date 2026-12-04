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
- No availability checking: `@available(macOS …)` is ignored on Linux, so using a macOS 15/26
  API without `if #available` is not caught.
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

Warnings worth a look on the first macOS build (not errors): `PermissionsService.map(_:
CLAuthorizationStatus)` doesn't name `.authorizedWhenInUse` (macOS 11+; handled by
`@unknown default`); `GIFWidget.load()` captures `[weak self]` var in a detached task.

## Maintaining

- New Apple API used in Harbor → add it to the matching stub with the SDK's real signature
  (labels, optionality, `@MainActor`, `@Sendable`), not a permissive catch-all.
- New Harbor target → add it to `HARBOR=(...)` in the script (keep in sync with Package.swift).
- New Apple framework → add a `stubs/Sources/<Module>/` directory and a `STUB_DEPS` entry.
