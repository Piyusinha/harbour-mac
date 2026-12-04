# stubs/ — Linux-only type-check scaffolding

**Not part of Harbor. Never linked into the app, never built by `Package.swift`, never shipped.**

These are hand-written stand-ins for the Apple SDK modules Harbor imports (SwiftUI, AppKit,
Combine, WebKit, EventKit, ...), with the same module names. `scripts/stub-typecheck.sh`
builds a throw-away SwiftPM package in `$TMPDIR` where every Harbor target also depends on
these modules, so the whole app can be *type-checked* in a Linux container that has no
macOS SDK.

- Declarations are written from memory of the macOS 14–26 SDKs: names, argument labels,
  optionality, generic constraints, `@MainActor`/`@preconcurrency`, `@Sendable` closures.
  Bodies are placeholders (`fatalError()`, `{}`) — nothing here runs.
- `DarwinFoundationShim` is imported implicitly into every file (`-import-module`). It holds
  what `import Foundation` gives you on macOS but not on Linux: CoreFoundation types (as
  typealiases of their toll-free-bridged NS classes), MacTypes (`Rect`, `Point`, ...),
  `CGVector`/`CGAffineTransform`, `DistributedNotificationCenter`, `NSAppleScript`,
  `NSItemProvider`, KVO `observe`, URLSession (FoundationNetworking), etc.
- `Darwin` adds the Mach/BSD APIs Glibc lacks plus a few documented adapters for places where
  Glibc's import differs from Darwin's (e.g. `SOCK_STREAM`'s type).
- `IOKit_ps` stands for the `IOKit.ps` submodule (the script rewrites the import).
- `Carbon` holds only the HIToolbox Carbon Event hot-key API (`RegisterEventHotKey`,
  `InstallEventHandler`, `GetEventParameter`, `kVK_*`, modifier bits). Anonymous-enum constants
  import as `Int`; `ItemCount`/`ByteCount` come from the MacTypes stub, so Harbor converts with
  `ItemCount(…)`/`ByteCount(…)` and compiles whichever integer type the real SDK uses.
- Mark APIs newer than macOS 14 `@available(macOS N, *)` (and deprecations
  `@available(macOS, deprecated: V)`): the script turns them into deprecations that Linux
  does report, to emulate availability checking.
- When the type-check fails, decide whether the stub or the app is wrong; prefer Apple's
  documented API. Add to the stubs faithfully — a permissive stub hides real errors.

See [Docs/notes/stub-typecheck.md](../Docs/notes/stub-typecheck.md) for how it works, its
limits and the bugs it has found.
