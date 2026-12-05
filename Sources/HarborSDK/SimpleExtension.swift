#if canImport(SwiftUI)
import SwiftUI
import HarborCore

/// The quickest way to write a native extension: give a manifest and a view
/// builder per widget kind.
///
/// ```swift
/// let ext = SimpleExtension(manifest: manifest) { kind, context in
///     switch kind {
///     case "hello": AnyView(Text("Hello \(context.size.displayName)"))
///     default: nil
///     }
/// }
/// ```
@MainActor
open class SimpleExtension: HarborExtension {
    public let manifest: ExtensionManifest
    public private(set) var context: ExtensionContext?
    private let widgetBuilder: (String, WidgetContext) -> AnyView?
    private let onActivate: ((ExtensionContext) async throws -> Void)?

    public init(manifest: ExtensionManifest,
                onActivate: ((ExtensionContext) async throws -> Void)? = nil,
                widget: @escaping (String, WidgetContext) -> AnyView?) {
        self.manifest = manifest
        self.onActivate = onActivate
        self.widgetBuilder = widget
    }

    open func activate(context: ExtensionContext) async throws {
        self.context = context
        try await onActivate?(context)
    }

    open func deactivate() { context = nil }

    open func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
        widgetBuilder(kind, context)
    }

    // Interaction hooks (overridable; defaults match the protocol's).
    open func handleTap(kind: String, context: InteractionContext) {}
    open func handleDrop(urls: [URL], kind: String, context: InteractionContext) -> Bool { false }
    open func acceptsDrop(kind: String) -> Bool { manifest.acceptsDrops }
}
#endif
