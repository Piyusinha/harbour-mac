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
    /// Optional panel shown above the dock item when it's clicked (like a folder's
    /// pop-up). When non-nil, a click opens it instead of `performDockItemAction`.
    func makeDockItemPanel(kind: String, context: DockItemContext) -> AnyView?
    /// Optional card shown above the widget or dock item while the pointer rests
    /// on it (a glanceable status; it never takes the keyboard).
    func makeHoverCard(kind: String, context: DockItemContext) -> AnyView?

    /// Optional settings UI. If nil, Harbor renders a form from `manifest.settings`.
    func makeSettingsView(context: ExtensionContext) -> AnyView?

    /// Optional small view (a mascot, a flag) the dock draws sitting on its top
    /// edge, centred over your widget's tile, outside the tile so it isn't clipped.
    /// Your view's bottom edge rests on the dock's edge; offset it down to let parts
    /// hang over the glass. Read `\.harborTopperScale` to size it with the icons.
    /// It never takes clicks. Return an empty view when there's nothing to show.
    func makeTileTopper(kind: String, context: DockItemContext) -> AnyView?

    /// A widget or dock item of yours was activated: clicked (where your view doesn't
    /// handle the click itself), or Return / VoiceOver on the focused tile.
    /// `context.widget` is nil for dock items. Default: dock items call
    /// `performDockItemAction`, widgets do nothing.
    func handleTap(kind: String, context: InteractionContext)

    /// Files were dropped on a widget or dock item of yours. Return true if you took them.
    /// The dock only offers the drop when `acceptsDrop(kind:)` is true. Default: false.
    func handleDrop(urls: [URL], kind: String, context: InteractionContext) -> Bool

    /// Whether the dock highlights your tile and accepts files dragged onto it.
    /// Default: `"actions": {"onDrop": true}` in the manifest (`manifest.acceptsDrops`).
    func acceptsDrop(kind: String) -> Bool
}

public extension HarborExtension {
    func deactivate() {}
    func makeDockItemView(kind: String, context: DockItemContext) -> AnyView? { nil }
    func performDockItemAction(kind: String, context: DockItemContext) {}
    func makeDockItemPanel(kind: String, context: DockItemContext) -> AnyView? { nil }
    func makeHoverCard(kind: String, context: DockItemContext) -> AnyView? { nil }
    func makeSettingsView(context: ExtensionContext) -> AnyView? { nil }
    func makeTileTopper(kind: String, context: DockItemContext) -> AnyView? { nil }
    func handleTap(kind: String, context: InteractionContext) {
        guard context.widget == nil else { return }
        performDockItemAction(kind: kind, context: DockItemContext(itemID: context.itemID, extensionContext: context.extensionContext))
    }
    func handleDrop(urls: [URL], kind: String, context: InteractionContext) -> Bool { false }
    func acceptsDrop(kind: String) -> Bool { manifest.acceptsDrops }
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
