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

    /// Folder extensions carry a DEV tag while developer mode is on.
    private var isDevelopment: Bool {
        registry.developerMode && registry.record(instance.extensionID)?.source.folderURL != nil
    }

    var body: some View {
        let generation = registry.reloadGeneration[instance.extensionID] ?? 0
        Group {
            switch registry.resolveWidget(instanceID: itemID, instance: instance) {
            case .view(let view):
                WidgetContainer(render: render, onRetry: { Task { await registry.reload(instance.extensionID) } },
                                isDevelopment: isDevelopment) { view }
            case .unavailable(let title, let message, let symbol, let canRetry):
                WidgetContainer(render: render, onRetry: nil, isDevelopment: isDevelopment) {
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
/// content margins, the `harborWidget` environment, and the lifecycle tiles
/// Harbor draws itself (design board 8, "Lifecycle"): a skeleton before the
/// first load, a spinner while loading, and the empty and error tiles. The
/// extension's own view stays in the hierarchy (invisible) in those phases so
/// it can keep reporting its phase.
public struct WidgetContainer<Content: View>: View {
    let render: WidgetRenderInfo
    let onRetry: (() -> Void)?
    let isDevelopment: Bool
    let content: Content

    @State private var phase: WidgetPhase = .ready
    @State private var marginsDisabled = false
    @State private var backgroundHidden = false
    @State private var badge: String?

    /// - Parameter isDevelopment: draws the blue DEV tag used for folder extensions in developer mode.
    public init(render: WidgetRenderInfo, onRetry: (() -> Void)? = nil, isDevelopment: Bool = false, @ViewBuilder content: () -> Content) {
        self.render = render
        self.onRetry = onRetry
        self.isDevelopment = isDevelopment
        self.content = content()
    }

    private var metrics: WidgetMetrics { render.metrics }
    private var radius: CGFloat { CGFloat(metrics.cornerRadius) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
    private var showsContent: Bool { phase == .ready }

    public var body: some View {
        ZStack {
            if !backgroundHidden || !showsContent {
                WidgetToneBackground(tone: render.tone, accent: render.accent, cornerRadius: radius)
            }
            styledContent
            phaseOverlay
        }
        .frame(width: CGFloat(metrics.width), height: CGFloat(metrics.height))
        .clipShape(shape)
        .overlay(alignment: .topTrailing) { cornerDecoration }
        .animation(render.reduceMotion ? nil : .easeInOut(duration: 0.2), value: phase)
    }

    private var styledContent: some View {
        content
            .environment(\.harborWidget, render)
            .padding(marginsDisabled ? 0 : CGFloat(metrics.padding))
            .frame(width: CGFloat(metrics.width), height: CGFloat(metrics.height))
            .redacted(reason: render.isPlaceholder ? .placeholder : [])
            .overlay { if render.isPlaceholder && !render.reduceMotion { Shimmer().allowsHitTesting(false) } }
            .opacity(showsContent ? 1 : 0)
            .allowsHitTesting(showsContent && !render.isEditing)
            .accessibilityHidden(!showsContent)
            .onPreferenceChange(WidgetPhasePreferenceKey.self) { phase = $0 }
            .onPreferenceChange(WidgetContentMarginsDisabledKey.self) { marginsDisabled = $0 }
            .onPreferenceChange(WidgetBackgroundHiddenKey.self) { backgroundHidden = $0 }
            .onPreferenceChange(WidgetBadgePreferenceKey.self) { badge = $0 }
    }

    @ViewBuilder private var cornerDecoration: some View {
        if let badge, !badge.isEmpty {
            WidgetCornerBadge(text: badge).offset(x: 5, y: -5)
        } else if isDevelopment {
            DevelopmentTag().offset(x: 7, y: -7)
        }
    }

    @ViewBuilder private var phaseOverlay: some View {
        switch phase {
        case .placeholder:
            PlaceholderSkeleton(render: render)
        case .loading:
            LoadingTile(render: render)
        case .empty(let message):
            PhaseMessage(style: .empty, message: message, render: render, onRetry: nil)
        case .error(let message):
            PhaseMessage(style: .error, message: message, render: render, onRetry: onRetry)
        case .ready:
            EmptyView()
        }
    }
}

/// Skeleton drawn before an extension's first load: a tile-sized square and,
/// when there is room, three bars.
struct PlaceholderSkeleton: View {
    let render: WidgetRenderInfo

    var body: some View {
        let pad = CGFloat(render.metrics.padding)
        let side = CGFloat(render.metrics.height) - pad * 2
        let fill = render.primary.opacity(0.10)
        let faint = render.primary.opacity(0.06)
        HStack(spacing: pad) {
            RoundedRectangle(cornerRadius: CGFloat(render.metrics.innerCornerRadius), style: .continuous)
                .fill(fill)
                .frame(width: side, height: side)
            if render.size != .small {
                VStack(alignment: .leading, spacing: side * 0.13) {
                    Capsule().fill(fill).frame(maxWidth: .infinity).frame(height: side * 0.17)
                    Capsule().fill(faint).frame(width: side * 1.0, height: side * 0.17)
                    Capsule().fill(faint).frame(maxWidth: .infinity).frame(height: side * 0.1)
                }
            }
        }
        .padding(pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel(Text("Loading"))
    }
}

/// Spinner (and, from M up, a "Loading…" label) while `load()` runs.
struct LoadingTile: View {
    let render: WidgetRenderInfo

    var body: some View {
        HStack(spacing: 8 * render.scale) {
            ProgressView().controlSize(.small).tint(render.accentColor)
            if render.size != .small {
                Text("Loading…")
                    .font(.widgetText(10, scale: render.scale))
                    .foregroundStyle(render.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Loading"))
    }
}

/// The empty and error tiles. From M up the icon sits left of the text (and
/// Retry on the right); in S everything is stacked.
struct PhaseMessage: View {
    enum Style { case empty, error }

    let style: Style
    let message: String
    let render: WidgetRenderInfo
    let onRetry: (() -> Void)?

    private var s: CGFloat { render.scale }
    private var isCompact: Bool { render.size == .small }
    private static var errorRed: Color { Color(red: 1, green: 0.23, blue: 0.19) }

    var body: some View {
        Group {
            if isCompact {
                VStack(spacing: 3 * s) {
                    icon
                    texts(alignment: .center)
                    retryButton
                }
            } else {
                HStack(spacing: 10 * s) {
                    icon
                    texts(alignment: .leading)
                    Spacer(minLength: 0)
                    retryButton
                }
            }
        }
        .padding(CGFloat(render.metrics.padding) * (isCompact ? 0.6 : 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var icon: some View {
        switch style {
        case .empty:
            Image(systemName: "tray")
                .font(.system(size: (isCompact ? 14 : 20) * s, weight: .regular))
                .foregroundStyle(render.secondary)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: (isCompact ? 14 : 20) * s, weight: .semibold))
                .foregroundStyle(Self.errorRed)
        }
    }

    private func texts(alignment: HorizontalAlignment) -> some View {
        let textAlignment: TextAlignment = alignment == .center ? .center : .leading
        return VStack(alignment: alignment, spacing: 1 * s) {
            if style == .error {
                Text("Couldn't load")
                    .font(.widgetText(isCompact ? 9 : 10.5, weight: .semibold, scale: s))
                    .foregroundStyle(render.primary)
                    .lineLimit(1)
            }
            Text(message)
                .font(.widgetText(isCompact ? 8.5 : 9.5, scale: s))
                .foregroundStyle(render.secondary)
                .multilineTextAlignment(textAlignment)
                .lineLimit(isCompact ? 2 : 3)
        }
    }

    @ViewBuilder private var retryButton: some View {
        if style == .error, let onRetry {
            Button("Retry", action: onRetry)
                .buttonStyle(.plain)
                .font(.widgetText(9.5, weight: .semibold, scale: s))
                .padding(.horizontal, 9 * s).padding(.vertical, 3 * s)
                .background(Capsule().fill(render.primary.opacity(0.1)))
                .foregroundStyle(render.primary)
        }
    }
}

/// Blue "DEV" tag on tiles of folder extensions while developer mode is on.
struct DevelopmentTag: View {
    var body: some View {
        Text("DEV")
            .font(.system(size: 9.5, weight: .heavy))
            .tracking(0.6)
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(red: 0.04, green: 0.52, blue: 1)))
            .accessibilityLabel(Text("Development build"))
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
