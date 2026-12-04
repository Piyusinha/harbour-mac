# Harbor architecture

Harbor is a SwiftUI + AppKit app built as a Swift package (macOS 14+, Liquid Glass on macOS 26).
The code follows a layered, dependency-injected design so that most logic is pure and unit tested.
This document describes the code as it is after the architecture review (Docs/CODE_REVIEW.md).

## Modules

```
HarborApp              composition root (executable): AppContainer, AppDelegate, dock panels/windows
  └ HarborUI           DockStore (single source of truth), DockRootView, pop-ups, edit mode,
                       gallery, settings, onboarding
      ├ HarborWidgets      built-in widgets, one ordinary HarborExtension (dog-fooding the SDK)
      ├ HarborExtensionHost  extension discovery, runtimes (native / script / web), registry,
      │                    permission gating, health/Safe Mode, developer reload, settings views
      ├ ClaudeStatusPlugin optional extension: Claude Code hooks → local socket → widget + dock item
      ├ HarborDesign       design system: glass material, squircle icons, tokens, pop-overs, palettes
      │   └ HarborSDK      public extension API; re-exports HarborCore (`@_exported import`)
      └ HarborPlatform     macOS adapters for the service protocols
          └ HarborCore     Foundation-only domain; builds and is tested on Linux
```

Exact target dependencies (Package.swift; SwiftPM enforces them, so no lower module can import a
higher one):

| Target | Depends on |
|---|---|
| HarborCore | — (Foundation only) |
| HarborSDK | HarborCore |
| HarborPlatform | HarborCore |
| HarborDesign | HarborCore, HarborSDK |
| HarborWidgets | HarborCore, HarborSDK, HarborDesign (no HarborPlatform: built-ins use only SDK services) |
| HarborExtensionHost | HarborCore, HarborSDK, HarborDesign |
| ClaudeStatusPlugin | HarborCore, HarborSDK, HarborDesign |
| HarborUI | every module above |
| HarborApp | everything |

## Rules
- Lower layers never import higher ones (enforced by the package graph).
- `HarborCore` imports Foundation only. Pure logic (layout, geometry, parsing, policies, state
  machines, copy and formatting) lives here and is unit tested (`Tests/HarborCoreTests`).
- UI talks to the system through the protocols in `HarborCore/Services/ServiceProtocols.swift`
  (`DockServices` in HarborUI, `ExtensionServices` in HarborSDK). Only `HarborApp/AppContainer.swift`
  constructs the concrete `HarborPlatform` classes. Known exceptions are listed in
  Docs/CODE_REVIEW.md (icons via `IconProvider.shared`, a few `NSWorkspace` calls in views).
- All layout mutations go through `DockEditor` (invariants + undo) via `DockStore.edit`. All settings
  writes go through `SettingsStoring` (`JSONFileSettingsStore`: atomic JSON + backup + migrations).
- User-visible errors go through `DockStore.reportError(_:)`, which logs and sets `lastError`
  (shown by the status menu and Settings). Logging goes through `HarborLogger` (`OSLogLogger` in
  the app, `PrintLogger` in tests); extensions get a `ScopedLogger` that also feeds the developer log.
- Built-in widgets are extensions and get services only through `ExtensionContext.services`.
- Observation contracts use `HarborSubscription` handles (Foundation-only, `Broadcaster`); UI
  adapters hop to the main actor and publish with `@Published`.
- Generic-sounding core types are prefixed (`HarborRect`, `HarborClock`, `HarborSubscription`).

## Key types

| Area | Types |
|---|---|
| Model (Core) | `HarborSettings`, `DockSpace`, `DockLayout`, `DockItem`/`DockItemContent`, `DockAppearance`, `DockBehaviour`, `Preset`, `AppStatus` |
| Logic (Core) | `DockEditor`, `DockLayoutEngine`, `Magnification`, `DockGeometry`, `DockSceneLayout`, `AutoHideController`, `MinimizedWindowsMonitor`, `ManifestValidator`, `ExtensionStatusResolver`, `ExtensionPolicy`, `ExtensionFailurePolicy`, `SafeModePolicy`, `ScriptOutputParser`, `ClaudeHookEvent`, `WidgetFormat`, `ActivityMonitor` |
| Persistence (Core) | `SettingsStoring` → `JSONFileSettingsStore`, `InMemorySettingsStore`; `KeyValueStoring` → `FileKeyValueStore`, `InMemoryKeyValueStore` |
| SDK | `HarborExtension`, `ExtensionContext`, `ExtensionServices`, `ExtensionHost`, `WidgetRenderInfo`, `SimpleExtension` |
| Platform | one class per service protocol (Docs/CONTRACTS.md), plus `IconProvider`, `AXElement`, `ProcessRunner`, `SystemActivityObserver`, `WallpaperSampler` |
| Host | `ExtensionRegistry`, `ExtensionRecord`, `ExtensionDiagnostics`, `NativeBundleLoader`, `ScriptExtension`/`ScriptRunner`, `WebExtension`, `WidgetHostView`/`WidgetContainer` |
| UI | `DockStore`, `DockServices`, `DockRootView`, `DockInteractionModel`, `DockHostBridge`, `SettingsRootView` |
| App | `AppContainer`, `AppDelegate`, `DockWindowManager` → `DockWindowController` → `DockPanel`, `StatusMenuController`, `CrashWatchdog`, `GlobalHotKeyController`, `WallpaperTintObserver`, `SystemAppearanceObserver` |

## Key flows
- Start-up: `HarborMain` → `AppDelegate` builds `AppContainer` (services → `DockStore` →
  `ExtensionRegistry`, built-ins registered) → `CrashWatchdog` → system Dock hidden if enabled →
  `DockWindowManager` opens one `DockWindowController` per display → status menu and hot keys →
  onboarding on first run → `registry.discover()`.
- Running apps: `NSWorkspace` notifications → `WorkspaceRunningAppsService` → `DockStore.runningApps`
  → `DockLayoutEngine` rows → `DockRootView` (`DockSceneLayout` gives every tile's rect and scale).
- Magnification: `DockSceneLayout` uses `Magnification.layout(widths:magnifiable:gap:pointer:)`;
  only `DockItemContent.isMagnifiable` tiles grow (never widgets).
- Editing: views call `DockStore` methods → `DockStore.edit` → `DockEditor` (validated, undoable)
  → debounced `JSONFileSettingsStore.save`.
- Hiding the system Dock: `SystemDockController` saves the user's `autohide`/`autohide-delay`, sets
  `autohide=1` and a 1000 s delay, restarts the Dock, and restores on quit; `CrashWatchdog` restores
  after a crash.
- Extensions: `ExtensionScanner` scans `~/Library/Application Support/Harbor/Extensions/*/manifest.json`
  → `ManifestValidator` → `ExtensionStatusResolver` → runtime loader (native / script / web) →
  `ExtensionRegistry` (permission-gated `ExtensionContext`, failure policy, Safe Mode) →
  `WidgetHostView`/`WidgetContainer` (tone, radius, placeholder and phase overlays). Badges, progress
  and status pills reach the dock through `ExtensionHostDelegate` (`StoreExtensionHostAdapter`).

## Tooling (Linux, no Xcode)
- `scripts/linux-check.sh`: `swiftc -parse` on every file, then builds `HarborCore` and runs
  `HarborCoreTests` (363 tests at the last review).
- `scripts/stub-typecheck.sh [TARGET…]`: type-checks every module against hand-written Apple-SDK
  stand-ins in `stubs/Sources`, mirroring the package graph (keep its `HARBOR` list in sync with
  Package.swift). It emulates `@available(macOS 15+/26)` checks and fails on unguarded use. See
  Docs/notes/stub-typecheck.md. Both scripts must pass before every push; neither replaces a
  macOS build.
