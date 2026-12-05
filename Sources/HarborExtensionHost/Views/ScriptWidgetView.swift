import SwiftUI
import HarborCore
import HarborSDK

/// Declarative templates for script output, one layout per size class.
struct ScriptWidgetView: View {
    @ObservedObject var model: ScriptWidgetModel
    let size: WidgetSize
    /// A tap on the tile (nil) or on one of its lines (the item's index): opens `href`,
    /// runs a `bash=` action or the manifest's `onTap` (`ScriptInteraction.tap`).
    let onTap: (Int?) -> Void
    @Environment(\.harborWidget) private var render

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { onTap(nil) }
            .onAppear { model.appeared(size: size, tone: render.tone) }
            .onDisappear { model.disappeared() }
            .widgetPhase(model.phase)
            .widgetBadge(model.output?.badge)
            .contextMenu { Button("Refresh") { Task { await model.refresh() } } }
    }

    @ViewBuilder private var content: some View {
        let out = model.output ?? ScriptWidgetOutput(title: "Loading", subtitle: "Extension")
        switch size {
        case .small: small(out)
        case .medium: medium(out)
        case .large: large(out)
        }
    }

    private var accent: Color { Color(rgba: model.output?.color ?? render.accent) }
    private var s: CGFloat { render.scale }

    // S: symbol, big title, subtitle — or a ring if there is progress.
    @ViewBuilder private func small(_ out: ScriptWidgetOutput) -> some View {
        if let p = out.progress {
            ZStack {
                ProgressRing(progress: p, color: accent, lineWidth: 6 * s)
                VStack(spacing: 0) {
                    if let sym = out.symbol { Image(systemName: sym).font(.system(size: 11 * s, weight: .semibold)).foregroundStyle(accent) }
                    Text(out.value ?? out.title).font(.widgetRounded(13, weight: .bold, scale: s)).lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(render.primary)
                }
            }
            .padding(2 * s)
        } else {
            VStack(alignment: .leading, spacing: 2 * s) {
                if let sym = out.symbol { Image(systemName: sym).font(.system(size: 14 * s, weight: .semibold)).foregroundStyle(accent) }
                Spacer(minLength: 0)
                Text(out.value ?? out.title).font(.widgetRounded(18, weight: .bold, scale: s)).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(render.primary)
                if let sub = out.subtitle ?? (out.value != nil ? out.title : nil) {
                    Text(sub).font(.widgetText(9.5, scale: s)).lineLimit(1).foregroundStyle(render.secondary)
                }
            }
        }
    }

    // M: headline on the left, up to three items on the right.
    private func medium(_ out: ScriptWidgetOutput) -> some View {
        HStack(alignment: .top, spacing: 10 * s) {
            small(ScriptWidgetOutput(title: out.title, subtitle: out.subtitle, value: out.value, progress: out.progress, symbol: out.symbol, color: out.color))
                .frame(maxWidth: .infinity, alignment: .leading)
            if !out.items.isEmpty {
                VStack(alignment: .leading, spacing: 3 * s) {
                    ForEach(Array(out.items.prefix(3).enumerated()), id: \.offset) { i, item in row(item, index: i, compact: true) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // L: title row plus a list with optional progress bars.
    private func large(_ out: ScriptWidgetOutput) -> some View {
        VStack(alignment: .leading, spacing: 4 * s) {
            HStack(spacing: 6 * s) {
                if let sym = out.symbol { Image(systemName: sym).font(.system(size: 12 * s, weight: .semibold)).foregroundStyle(accent) }
                Text(out.title).font(.widgetRounded(13, weight: .bold, scale: s)).lineLimit(1).foregroundStyle(render.primary)
                Spacer(minLength: 4)
                if let v = out.value { Text(v).font(.widgetRounded(13, weight: .semibold, scale: s)).foregroundStyle(accent) }
            }
            if let sub = out.subtitle { Text(sub).font(.widgetText(9.5, scale: s)).lineLimit(1).foregroundStyle(render.secondary) }
            if let p = out.progress { ProgressBar(progress: p, color: accent).frame(height: 4 * s) }
            ForEach(Array(out.items.prefix(4).enumerated()), id: \.offset) { i, item in row(item, index: i, compact: false) }
            Spacer(minLength: 0)
        }
    }

    private func row(_ item: ScriptWidgetOutput.Item, index: Int, compact: Bool) -> some View {
        let color = Color(rgba: item.color ?? model.output?.color ?? render.accent)
        return VStack(alignment: .leading, spacing: 2 * s) {
            HStack(spacing: 4 * s) {
                if let sym = item.symbol { Image(systemName: sym).font(.system(size: 9 * s, weight: .semibold)).foregroundStyle(color) }
                Text(item.title).font(.widgetText(compact ? 9.5 : 10.5, scale: s)).lineLimit(1).foregroundStyle(render.primary)
                Spacer(minLength: 2)
                if let v = item.value { Text(v).font(.widgetText(compact ? 9.5 : 10.5, weight: .semibold, scale: s)).foregroundStyle(render.secondary) }
            }
            if let p = item.progress, !compact { ProgressBar(progress: p, color: color).frame(height: 3 * s) }
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap(index) }
    }
}

struct ProgressRing: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: lineWidth)
            Circle().trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityElement()
        .accessibilityValue(Text("\(Int(progress * 100)) percent"))
    }
}

struct ProgressBar: View {
    var progress: Double
    var color: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.2))
                Capsule().fill(color).frame(width: max(geo.size.height, geo.size.width * progress))
            }
        }
        .accessibilityElement()
        .accessibilityValue(Text("\(Int(progress * 100)) percent"))
    }
}
