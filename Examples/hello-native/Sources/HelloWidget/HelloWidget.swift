import SwiftUI
import HarborSDK

/// Principal class named in the bundle's Info.plist (`NSPrincipalClass`).
@objc(HelloWidgetPrincipal)
final class HelloWidgetPrincipal: HarborExtensionPrincipal {
    @MainActor override func makeExtension() -> HarborExtension? { HelloWidgetExtension() }
}

/// A native extension with one widget. Keep state here (or in an
/// ObservableObject it owns), not in the view: views are recreated freely.
@MainActor
final class HelloWidgetExtension: HarborExtension {
    // Must match manifest.json (the host checks the id).
    let manifest = ExtensionManifest(
        id: "com.example.hello-native",
        name: "Hello (native)",
        version: SemanticVersion(1, 0, 0),
        runtime: .native,
        entry: "HelloWidget.bundle",
        widgets: [WidgetContribution(kind: "hello", name: "Hello", sizes: [.small, .medium], defaultSize: .small)])

    private var context: ExtensionContext?

    func activate(context: ExtensionContext) async throws {
        self.context = context
        let launches = (context.storage.value(forKey: "launches")?.intValue ?? 0) + 1
        context.storage.set(.number(Double(launches)), forKey: "launches")
        context.logger.info("Hello activated \(launches) times")
    }

    func deactivate() { context = nil }

    func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
        guard kind == "hello" else { return nil }
        return AnyView(HelloView(name: context.configuration("name")?.stringValue ?? "Harbor"))
    }
}

struct HelloView: View {
    let name: String
    @Environment(\.harborWidget) private var widget

    var body: some View {
        VStack(alignment: .leading, spacing: 2 * widget.scale) {
            Image(systemName: "hand.wave.fill")
                .font(.system(size: 16 * widget.scale))
                .foregroundStyle(widget.accentColor)
            Spacer(minLength: 0)
            Text("Hello,")
                .font(.widgetText(11, scale: widget.scale))
                .foregroundStyle(widget.secondary)
            Text(name)
                .font(.widgetRounded(17, weight: .bold, scale: widget.scale))
                .foregroundStyle(widget.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetPhase(.ready)
    }
}
