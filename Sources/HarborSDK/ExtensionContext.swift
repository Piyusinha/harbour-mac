#if canImport(SwiftUI)
import SwiftUI
import HarborCore

/// Services an extension may use. Each property is nil unless the extension
/// declared (and the user granted) the matching permission.
public struct ExtensionServices {
    public var nowPlaying: NowPlayingProviding?
    public var systemStats: SystemStatsProviding?
    public var weather: WeatherProviding?
    public var calendar: CalendarProviding?
    public var runningApps: RunningAppsProviding?
    public var appControl: AppControlling?

    public init(nowPlaying: NowPlayingProviding? = nil, systemStats: SystemStatsProviding? = nil, weather: WeatherProviding? = nil,
                calendar: CalendarProviding? = nil, runningApps: RunningAppsProviding? = nil, appControl: AppControlling? = nil) {
        self.nowPlaying = nowPlaying; self.systemStats = systemStats; self.weather = weather
        self.calendar = calendar; self.runningApps = runningApps; self.appControl = appControl
    }
}

/// Host-side functionality exposed to an extension.
@MainActor
public protocol ExtensionHost: AnyObject {
    func reloadWidgets(extensionID: String)
    func setProgress(_ progress: Double?, forAppBundleID: String, extensionID: String)
    func setBadge(_ badge: String?, forAppBundleID: String, extensionID: String)
    func postNotification(title: String, body: String, extensionID: String)
    func openURL(_ url: URL)
    /// Shows a live status pill above an app's dock icon; nil clears it.
    func setStatus(_ status: AppStatus?, forAppBundleID: String, extensionID: String)
    /// Shows one of the extension's widgets at the front of the dock's widget
    /// group until it is cleared (nil kind). Not saved in the layout.
    func setTransientWidget(kind: String?, size: WidgetSize, extensionID: String)
}

extension ExtensionHost {
    /// Default for hosts written before status pills existed: ignore.
    public func setStatus(_ status: AppStatus?, forAppBundleID: String, extensionID: String) {}
    /// Default for hosts without transient widgets: ignore.
    public func setTransientWidget(kind: String?, size: WidgetSize, extensionID: String) {}
}

/// Everything an extension receives when activated.
@MainActor
public final class ExtensionContext {
    public let manifest: ExtensionManifest
    public let logger: HarborLogger
    public let storage: KeyValueStoring
    public let services: ExtensionServices
    /// A writable directory private to the extension.
    public let supportDirectory: URL
    /// The extension folder (nil for built-ins).
    public let bundleDirectory: URL?
    public private(set) var settings: [String: JSONValue]
    public let grantedPermissions: Set<String>
    private weak var host: ExtensionHost?
    private var settingsObservers: [UUID: ([String: JSONValue]) -> Void] = [:]

    public init(manifest: ExtensionManifest, logger: HarborLogger, storage: KeyValueStoring, services: ExtensionServices,
                supportDirectory: URL, bundleDirectory: URL?, settings: [String: JSONValue], grantedPermissions: Set<String>, host: ExtensionHost?) {
        self.manifest = manifest; self.logger = logger; self.storage = storage; self.services = services
        self.supportDirectory = supportDirectory; self.bundleDirectory = bundleDirectory
        self.settings = settings; self.grantedPermissions = grantedPermissions; self.host = host
    }

    public var id: String { manifest.id }

    public func has(_ permission: ExtensionPermission) -> Bool { grantedPermissions.contains(permission.key) }

    /// A setting value, falling back to the manifest default.
    public func setting(_ key: String) -> JSONValue? {
        settings[key] ?? manifest.settings.first { $0.key == key }?.defaultValue
    }

    public func reloadWidgets() { host?.reloadWidgets(extensionID: id) }
    public func setProgress(_ p: Double?, forAppBundleID b: String) { host?.setProgress(p, forAppBundleID: b, extensionID: id) }
    public func setBadge(_ s: String?, forAppBundleID b: String) { host?.setBadge(s, forAppBundleID: b, extensionID: id) }
    /// Shows a status pill above the app's icon ("Exporting · 42 %", a call
    /// timer, a build result); nil clears it. See `AppStatus`.
    public func setStatus(_ status: AppStatus?, forAppBundleID b: String) { host?.setStatus(status, forAppBundleID: b, extensionID: id) }
    public func notify(title: String, body: String) { host?.postNotification(title: title, body: body, extensionID: id) }
    /// Puts one of your widgets at the front of the dock's widget group for as
    /// long as it matters (Dictation while it listens). It needs no place in the
    /// user's layout, isn't saved, and goes away with `hideTransientWidget()` or
    /// when the extension is turned off. A Medium or Large widget rests Small and
    /// opens on hover like the others. The kind must be one of your widgets.
    public func showTransientWidget(kind: String, size: WidgetSize = .small) {
        host?.setTransientWidget(kind: kind, size: size, extensionID: id)
    }
    public func hideTransientWidget() { host?.setTransientWidget(kind: nil, size: .small, extensionID: id) }
    public func open(_ url: URL) { host?.openURL(url) }

    /// Called by the host when the user edits settings.
    public func updateSettings(_ new: [String: JSONValue]) {
        settings = new
        settingsObservers.values.forEach { $0(new) }
    }

    public func observeSettings(_ handler: @escaping ([String: JSONValue]) -> Void) -> HarborSubscription {
        let id = UUID()
        settingsObservers[id] = handler
        return HarborSubscription { [weak self] in
            Task { @MainActor in self?.settingsObservers[id] = nil }
        }
    }
}

/// Per-instance information handed to `makeWidgetView`. Main-actor isolated
/// because `configuration(_:)` reads the (main-actor) extension settings.
@MainActor
public struct WidgetContext {
    public var instanceID: UUID
    public var instance: WidgetInstance
    public var extensionContext: ExtensionContext
    public init(instanceID: UUID, instance: WidgetInstance, extensionContext: ExtensionContext) {
        self.instanceID = instanceID; self.instance = instance; self.extensionContext = extensionContext
    }
    public var size: WidgetSize { instance.size }
    public var variant: String? { instance.style.variant }
    public func configuration(_ key: String) -> JSONValue? { instance.configuration[key] ?? extensionContext.setting(key) }
}

public struct DockItemContext {
    public var itemID: UUID
    public var extensionContext: ExtensionContext
    public init(itemID: UUID, extensionContext: ExtensionContext) { self.itemID = itemID; self.extensionContext = extensionContext }
}

/// Handed to `HarborExtension.handleTap` / `handleDrop`: which dock item was tapped or
/// dropped on. `widget` is the widget instance (size, configuration), nil for dock items.
@MainActor
public struct InteractionContext {
    public var itemID: UUID
    public var widget: WidgetInstance?
    public var extensionContext: ExtensionContext
    public init(itemID: UUID, widget: WidgetInstance?, extensionContext: ExtensionContext) {
        self.itemID = itemID; self.widget = widget; self.extensionContext = extensionContext
    }
    public var isDockItem: Bool { widget == nil }
    /// A per-instance setting (widget configuration first, then the extension's settings).
    public func configuration(_ key: String) -> JSONValue? { widget?.configuration[key] ?? extensionContext.setting(key) }
}
#endif
