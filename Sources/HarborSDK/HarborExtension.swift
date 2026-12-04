#if canImport(SwiftUI)
import SwiftUI
@_exported import HarborCore

/// The entry point every Harbor extension implements.
///
/// Built-in widgets, the optional Claude plug-in and third-party `.bundle`
/// extensions all conform to this protocol, so the host treats them the same.
///
/// Lifecycle: `activate` is called once after the user enabled the extension
/// and granted its permissions; `deactivate` when it is disabled, reloaded
/// (developer mode) or Harbor quits. Views are created on demand per widget
/// instance and may be thrown away at any time, so keep state in the extension
/// (or in an `ObservableObject` it owns), not in the view.
@MainActor
public protocol HarborExtension: AnyObject {
    var manifest: ExtensionManifest { get }

    func activate(context: ExtensionContext) async throws
    func deactivate()

    /// Returns the SwiftUI view for one widget instance, or nil if `kind` is unknown.
    /// Report loading/empty/error states with `.widgetPhase(_:)`.
    func makeWidgetView(kind: String, context: WidgetContext) -> AnyView?

    /// Optional icon-sized dock item (e.g. a quick action button).
    func makeDockItemView(kind: String, context: DockItemContext) -> AnyView?
    func performDockItemAction(kind: String, context: DockItemContext)

    /// Optional settings UI. If nil, Harbor renders a form from `manifest.settings`.
    func makeSettingsView(context: ExtensionContext) -> AnyView?
}

public extension HarborExtension {
    func deactivate() {}
    func makeDockItemView(kind: String, context: DockItemContext) -> AnyView? { nil }
    func performDockItemAction(kind: String, context: DockItemContext) {}
    func makeSettingsView(context: ExtensionContext) -> AnyView? { nil }
}

/// Principal class for native `.bundle` extensions. Subclass it, set it as the
/// bundle's `NSPrincipalClass`, and return your extension from `makeExtension()`.
///
/// ```swift
/// @objc(MyWidgetPrincipal)
/// final class MyWidgetPrincipal: HarborExtensionPrincipal {
///     override func makeExtension() -> HarborExtension? { MyWidgetExtension() }
/// }
/// ```
@objc(HarborExtensionPrincipal)
open class HarborExtensionPrincipal: NSObject {
    public override required init() { super.init() }
    /// The SDK version the bundle was compiled against; the host refuses
    /// bundles with a different major version.
    open class var sdkVersion: String { HarborSDKInfo.version.description }
    @MainActor open func makeExtension() -> HarborExtension? { nil }
}

public enum HarborSDKInfo {
    public static let version = SemanticVersion(1, 0, 0)
}
#endif

#if canImport(SwiftUI)
/// Built-in extensions adopt this to ship turned off (opt-in). Opt-in
/// extensions don't get their permissions implicitly: enabling them shows the
/// permission sheet.
@MainActor
public protocol HarborExtensionDefaults: AnyObject {
    var isEnabledByDefault: Bool { get }
}
#endif
