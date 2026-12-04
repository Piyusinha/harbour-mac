import SwiftUI
import HarborCore
import HarborSDK
import HarborDesign

/// Hosts one widget instance in the dock: resolves the extension, builds its
/// view, and wraps it in a `WidgetContainer`. Recreated when the extension
/// reloads (`reloadGeneration`).
struct WidgetHostView: View {
    @ObservedObject var registry: ExtensionRegistry
    let itemID: UUID
    let instance: WidgetInstance
    let render: WidgetRenderInfo

    var body: some View {
        let generation = registry.reloadGeneration[instance.extensionID] ?? 0
        Group {
            switch registry.resolveWidget(instanceID: itemID, instance: instance) {
            case .view(let view):
                WidgetContainer(render: render, onRetry: { Task { await registry.reload(instance.extensionID) } }) { view }
            case .unavailable(let title, let message, let symbol, let canRetry):
                WidgetContainer(render: render, onRetry: nil) {
                    UnavailableWidgetContent(title: title, message: message, symbol: symbol,
                                             onRetry: canRetry ? { Task { await registry.reload(instance.extensionID) } } : nil)
                }
            }
        }
        .id("\(itemID.uuidString)-\(generation)")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(registry.record(instance.extensionID)?.manifest.widget(kind: instance.kind)?.name ?? instance.kind))
    }
}

/// The chrome every widget gets: tone background with concentric radius,
/// content margins, the `harborWidget` environment, and phase overlays
/// (placeholder shimmer, loading spinner, empty message, error card).
public struct WidgetContainer<Content: View>: View {
    let render: WidgetRenderInfo
    let onRetry: (() -> Void)?
    let content: Content

    @State private var phase: WidgetPhase = .ready
    @State private var marginsDisabled = false
    @State private var badge: String?

    public init(render: WidgetRenderInfo, onRetry: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.render = render
        self.onRetry = onRetry
        self.content = content()
    }

    private var metrics: WidgetMetrics { render.metrics }
    private var radius: CGFloat { CGFloat(metrics.cornerRadius) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
    private var showsContent: Bool {
        switch phase { case .ready, .placeholder, .loading: return true; case .empty, .error: return false }
    }
    private var isPlaceholder: Bool { render.isPlaceholder || phase == .placeholder }

    public var body: some View {
        ZStack {
            WidgetToneBackground(tone: render.tone, accent: render.accent, cornerRadius: radius)
            content
                .environment(\.harborWidget, render)
                .padding(marginsDisabled ? 0 : CGFloat(metrics.padding))
                .frame(width: CGFloat(metrics.width), height: CGFloat(metrics.height))
                .redacted(reason: isPlaceholder ? .placeholder : [])
                .overlay { if isPlaceholder && !render.reduceMotion { Shimmer().allowsHitTesting(false) } }
                .opacity(showsContent ? (phase == .loading ? 0.55 : 1) : 0)
                .allowsHitTesting(showsContent && !render.isEditing)
                .onPreferenceChange(WidgetPhasePreferenceKey.self) { phase = $0 }
                .onPreferenceChange(WidgetContentMarginsDisabledKey.self) { marginsDisabled = $0 }
                .onPreferenceChange(WidgetBadgePreferenceKey.self) { badge = $0 }
            phaseOverlay
        }
        .frame(width: CGFloat(metrics.width), height: CGFloat(metrics.height))
        .clipShape(shape)
        .overlay(alignment: .topTrailing) {
            if let badge, !badge.isEmpty { WidgetCornerBadge(text: badge).offset(x: 5, y: -5) }
        }
        .animation(render.reduceMotion ? nil : .easeInOut(duration: 0.2), value: phase)
    }

    @ViewBuilder private var phaseOverlay: some View {
        switch phase {
        case .loading:
            ProgressView().controlSize(.small).tint(render.primary)
        case .empty(let message):
            PhaseMessage(symbol: "tray", message: message, render: render, action: nil)
        case .error(let message):
            PhaseMessage(symbol: "exclamationmark.triangle.fill", message: message, render: render, action: onRetry.map { ("Retry", $0) })
        case .ready, .placeholder:
            EmptyView()
        }
    }
}

/// Centered icon + message used by the empty and error phases.
struct PhaseMessage: View {
    let symbol: String
    let message: String
    let render: WidgetRenderInfo
    let action: (String, () -> Void)?

    var body: some View {
        let s = render.scale
        VStack(spacing: 3 * s) {
            Image(systemName: symbol)
                .font(.system(size: 13 * s, weight: .semibold))
                .foregroundStyle(symbol.contains("exclamation") ? Color.orange : render.secondary)
            Text(message)
                .font(.widgetText(render.size == .small ? 8.5 : 9.5, scale: s))
                .multilineTextAlignment(.center)
                .lineLimit(render.size == .small ? 2 : 3)
                .foregroundStyle(render.secondary)
            if let action {
                Button(action.0, action: action.1)
                    .buttonStyle(.plain)
                    .font(.widgetText(9, weight: .semibold, scale: s))
                    .padding(.horizontal, 8 * s).padding(.vertical, 2 * s)
                    .background(Capsule().fill(render.primary.opacity(0.12)))
                    .foregroundStyle(render.primary)
            }
        }
        .padding(CGFloat(render.metrics.padding) * 0.6)
        .accessibilityElement(children: .combine)
    }
}

/// Content for widgets that can't run (extension off, missing, failed).
struct UnavailableWidgetContent: View {
    let title: String
    let message: String
    let symbol: String
    let onRetry: (() -> Void)?
    @Environment(\.harborWidget) private var render

    var body: some View {
        let s = render.scale
        VStack(alignment: .leading, spacing: 2 * s) {
            Image(systemName: symbol).font(.system(size: 13 * s, weight: .semibold)).foregroundStyle(render.secondary)
            Spacer(minLength: 0)
            Text(title).font(.widgetText(10, weight: .semibold, scale: s)).lineLimit(1).foregroundStyle(render.primary)
            Text(message).font(.widgetText(8.5, scale: s)).lineLimit(2).foregroundStyle(render.secondary)
            if let onRetry {
                Button("Retry", action: onRetry).buttonStyle(.plain)
                    .font(.widgetText(9, weight: .semibold, scale: s)).foregroundStyle(render.accentColor)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A red badge like the ones on app icons.
struct WidgetCornerBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, text.count > 1 ? 5 : 0)
            .frame(minWidth: 18, minHeight: 18)
            .background(Capsule().fill(Color(red: 1, green: 0.23, blue: 0.19)))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
            .accessibilityLabel(Text("\(text) new"))
    }
}

/// A soft moving highlight drawn over redacted placeholder content.
struct Shimmer: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { geo in
            LinearGradient(stops: [.init(color: .white.opacity(0), location: 0),
                                   .init(color: .white.opacity(0.35), location: 0.5),
                                   .init(color: .white.opacity(0), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: geo.size.width * 0.6)
                .offset(x: phase * geo.size.width * 1.6)
                .blendMode(.plusLighter)
        }
        .clipped()
        .onAppear {
            withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
        }
    }
}
