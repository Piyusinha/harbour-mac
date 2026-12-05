# Cross-module contracts (for parallel work)

These names are fixed so modules can be written in parallel. Change them only together.

## HarborPlatform (macOS adapters) — all `public final class`, `public init()` unless noted
| Class | Conforms to |
|---|---|
| `OSLogLogger` (`init(subsystem: String = "app.harbor")`) | `HarborLogger` |
| `WorkspaceRunningAppsService` | `RunningAppsProviding` |
| `WorkspaceAppController` | `AppControlling` |
| `DockBadgeService` | `BadgeProviding` (AX on the hidden system Dock, polls ~2 s) |
| `FileStackService` | `FileStackProviding` |
| `TrashService` | `TrashProviding` |
| `WindowService` | `WindowProviding` (AX + ScreenCaptureKit) |
| `ScreenDisplayService` | `DisplayProviding` |
| `SystemDockController` | `SystemDockControlling` |
| `PermissionsService` | `PermissionsProviding` |
| `LaunchAtLoginService` | `LaunchAtLoginControlling` |
| `CarbonHotKeyService` | `GlobalHotKeyRegistering` (Carbon `RegisterEventHotKey`) |
| `IconProvider` (`static let shared`, `func icon(for app: AppReference, size: CGFloat) -> NSImage`, `func icon(forFile path: String, size: CGFloat) -> NSImage`) | — |

## HarborWidgets — data services live in HarborPlatform/… folders owned by the widgets work
| Class | Conforms to |
|---|---|
| `NowPlayingService` | `NowPlayingProviding` (media-control CLI → AppleScript Music/Spotify fallback) |
| `SystemStatsService` | `SystemStatsProviding` |
| `WeatherService` | `WeatherProviding` (Open-Meteo + CoreLocation, no API key) |
| `EventKitCalendarService` | `CalendarProviding` |
| `BuiltinWidgetsExtension` (in HarborWidgets, `public init()`) | `HarborExtension`, id `harbor.builtin`, one widget per `BuiltinWidget` case |

## HarborExtensionHost
```swift
@MainActor public final class ExtensionRegistry: ObservableObject, ExtensionHost {
    public init(services: ExtensionServices, logger: HarborLogger, supportDirectory: URL,
                hostVersion: SemanticVersion,
                stateProvider: @escaping (String) -> ExtensionUserState,
                stateWriter: @escaping (String, ExtensionUserState) -> Void)
    @Published public private(set) var records: [ExtensionRecord]
    public var hostDelegate: ExtensionHostDelegate?          // weak; DockStore adapter for badges/progress
    public func register(builtin: HarborExtension)
    public func discover() async                            // scan Extensions folder, load enabled
    public func setEnabled(_ id: String, _ enabled: Bool) async
    public func grant(_ id: String, permissions: [ExtensionPermission]) async
    public func install(from folderURL: URL) throws -> ExtensionManifest
    public func uninstall(_ id: String) throws
    public func reload(_ id: String) async
    public var developerMode: Bool { get set }               // watches folders and hot-reloads
    public var widgetCatalog: [WidgetCatalogEntry] { get }   // for the gallery
    public func widgetView(for item: DockItem, render: WidgetRenderInfo) -> AnyView   // WidgetHostView
    public func dockItemView(for item: DockItem, extensionID: String, kind: String) -> AnyView?
    // Health (additive): failure tracking, Safe Mode, developer diagnostics
    public let diagnostics: ExtensionDiagnostics             // per-extension log ring buffers + `toast`
    @Published public private(set) var safeModeReason: SafeModeReason?
    public var safeModeEnded: (() -> Void)?
    public func enterSafeMode(_ reason: SafeModeReason)      // before discover()
    public func exitSafeMode() async
    public func reenable(_ id: String) async                 // after "Stopped responding 3×"
    // Interaction (additive): taps and file drops on widgets / extension dock items
    public func handleTap(for item: DockItem)
    public func acceptsDrop(for item: DockItem) -> Bool
    @discardableResult public func handleDrop(urls: [URL], for item: DockItem) -> Bool
}
public struct ExtensionRecord: Identifiable { manifest, status: ExtensionStatus, source: ExtensionSource, lastError: String? }
public struct WidgetCatalogEntry: Identifiable, Hashable { extensionID, extensionName, contribution: WidgetContribution }
@MainActor public protocol ExtensionHostDelegate: AnyObject {
    func extensionSetBadge(_ badge: String?, bundleID: String); func extensionSetProgress(_ p: Double?, bundleID: String)
    func extensionSetStatus(_ status: AppStatus?, bundleID: String)   // defaulted no-op; DockStore.setStatus
}
// HarborSDK: ExtensionHost.setStatus(_:forAppBundleID:extensionID:) (defaulted no-op),
// ExtensionContext.setStatus(_:forAppBundleID:).
// HarborSDK: HarborExtension.handleTap(kind:context:), handleDrop(urls:kind:context:) -> Bool,
// acceptsDrop(kind:) (all defaulted), InteractionContext(itemID:widget:extensionContext:).
```
Views exported for Settings: `ExtensionsSettingsView(registry:)`, `PermissionSheet(record:onDecision:)`.

## HarborDesign (owned by the dock/app work)
`GlassBackground(material:tint:opacity:cornerRadius:)` (View), `SquircleShape`, `AppIconView(image:size:)`,
`HarborPopover` (glass pop-over container), `DesignTokens` (spacing, radii, colours), `WidgetToneBackground(tone:accent:cornerRadius:)`.

## HarborUI
`DockStore` and `DockServices` (written). `DockRootView(store:registry:displayID:screenID:bridge:)` is the dock content
(`screenID`, defaulted, is the physical display for the wallpaper tint: `DockStore.wallpaperTints`/`setWallpaperTints`,
`effectiveAppearance(forDisplay:screen:)`; sampled by `WallpaperTintObserver` in HarborApp with `WallpaperSampler` in HarborPlatform).
Settings: `SettingsRootView(store:registry:)`, `EditModeToolbar`, `WidgetGallerySheet`, `WidgetStylePopover`, `OnboardingView`.
