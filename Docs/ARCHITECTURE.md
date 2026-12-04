# Harbor architecture

Harbor is a SwiftUI + AppKit app built as a Swift package (macOS 14+, Liquid Glass on macOS 26).
The code follows a layered, dependency-injected design so that most logic is pure and unit tested.

```
HarborApp            composition root: AppDelegate, DI container, dock window controllers
  HarborUI           SwiftUI screens: dock, folder/stack pop-ups, edit mode, widget gallery,
                     settings, extensions, onboarding; view models (ObservableObject)
  HarborWidgets      built-in widgets, each an ordinary HarborExtension (dog-fooding the SDK)
  HarborExtensionHost  extension discovery, loading (native bundle / script / web), registry,
                     permission gating, developer reload
  ClaudeStatusPlugin optional plug-in: Claude Code hooks → local socket → dock tile/widget
  HarborDesign       design system: Liquid Glass material, squircle icons, tokens, pop-overs
  HarborSDK          public extension API (HarborExtension, ExtensionContext, WidgetContext,
                     widget environment, phase reporting). Third parties import only this.
  HarborPlatform     macOS adapters for the service contracts: NSWorkspace, AX, ScreenCaptureKit,
                     EventKit, CoreLocation, IOKit/SMC, MediaRemote/AppleScript, defaults(1)
  HarborCore         Foundation-only domain: models, layout engine, magnification, editor,
                     presets, manifests, permissions, parsers, state machines, service contracts
```

Rules
- Lower layers never import higher ones. `HarborCore` imports Foundation only and builds on Linux
  (`scripts/linux-check.sh`), so its tests run anywhere.
- UI talks to the system only through the protocols in `HarborCore/Services/ServiceProtocols.swift`.
  `HarborApp/AppContainer.swift` wires the concrete `HarborPlatform` implementations; previews and
  tests use fakes.
- All layout mutations go through `DockEditor` (invariants + undo). All settings writes go through
  `SettingsStoring` (atomic JSON + backup + migrations).
- Built-in widgets are extensions. Anything a built-in can do, a third-party extension can do.
- Observation contracts use `HarborSubscription` handles (Foundation-only); UI adapters convert to
  `@Published` on the main actor.

Key flows
- Running apps: `NSWorkspace` notifications → `RunningAppsService` → `DockViewModel` →
  `DockLayoutEngine.rows(...)` → `DockView`.
- Magnification: `Magnification.layout(widths:magnifiable:gap:pointer:)` gives offsets/scales;
  the dock view animates them. Widgets are never magnified.
- Hiding the system Dock: `SystemDockController` stores the user's original `autohide`,
  `autohide-delay` values, sets `autohide=1` and a 1000 s delay, restarts the Dock, and restores on
  quit/crash (a watchdog relaunch restores too).
- Extensions: `ExtensionDiscovery` scans `~/Library/Application Support/Harbor/Extensions/*/manifest.json`
  → `ManifestValidator` → `ExtensionStatusResolver` → loader by runtime → `ExtensionRegistry`
  → widget host view (`WidgetContainer`) that applies tone, radius, placeholder and phase overlays.
