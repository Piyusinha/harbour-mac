import SwiftUI
import HarborCore
import HarborSDK
import HarborDesign

/// A coloured, rounded SF Symbol chip as used in the System Settings sidebar.
struct SettingsIconChip: View {
    var symbolName: String
    var color: RGBAColor
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(LinearGradient(colors: [Color(rgba: color.mixed(with: .white, amount: 0.18)), Color(rgba: color)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbolName)
                    .font(.system(size: size * 0.58, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .accessibilityHidden(true)
    }
}

/// A row of round colour swatches with a selection ring (Appearance → Tint).
struct ColorSwatchRow: View {
    var colors: [RGBAColor]
    @Binding var selection: RGBAColor?
    var diameter: CGFloat = 20

    var body: some View {
        HStack(spacing: 9) {
            ForEach(colors, id: \.self) { c in
                let selected = selection == c
                Button { selection = c } label: {
                    Circle()
                        .fill(Color(rgba: c))
                        .frame(width: diameter, height: diameter)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.15), lineWidth: 0.5))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Color(rgba: c) : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SettingsColor.name(for: c))
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
    }
}

/// A pane title + description at the top of a settings page.
struct SettingsPaneHeader: View {
    var pane: SettingsPane
    var subtitle: String

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            SettingsIconChip(symbolName: pane.symbolName, color: pane.chipColor, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(pane.title).font(.title2.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Wallpaper-like gradient used behind previews (approved canvas look).
struct WallpaperGradient: View {
    var style: Int = 0

    var body: some View {
        let palettes: [[Color]] = [
            [Color(red: 0.14, green: 0.31, blue: 1.0), Color(red: 0.42, green: 0.18, blue: 0.85), Color(red: 0.77, green: 0.23, blue: 0.71)],
            [Color(red: 1.0, green: 0.60, blue: 0.27), Color(red: 0.89, green: 0.21, blue: 0.44), Color(red: 0.48, green: 0.17, blue: 0.72)],
            [Color(red: 0.10, green: 0.73, blue: 0.54), Color(red: 0.04, green: 0.55, blue: 0.55), Color(red: 0.10, green: 0.31, blue: 0.56)],
        ]
        let colors = palettes[abs(style) % palettes.count]
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(red: 0.39, green: 0.9, blue: 1.0).opacity(0.75), .clear],
                           center: .init(x: 0.14, y: 0.18), startRadius: 0, endRadius: 220)
        }
        .accessibilityHidden(true)
    }
}

/// A miniature, shape-only dock that mirrors the current appearance and layout.
/// Drawn with simple shapes so it is cheap and never touches real icons.
struct MiniDockPreview: View {
    var appearance: DockAppearance
    var layout: DockLayout
    var scale: CGFloat = 0.5

    private static let iconPalette: [Color] = [
        Color(red: 0.36, green: 0.84, blue: 1.0), Color(red: 0.2, green: 0.55, blue: 1.0), Color(red: 1.0, green: 0.37, blue: 0.37),
        Color(red: 0.19, green: 0.82, blue: 0.35), Color(red: 1.0, green: 0.62, blue: 0.04), Color(red: 0.75, green: 0.35, blue: 0.95),
        Color(red: 1.0, green: 0.84, blue: 0.04), Color(red: 0.55, green: 0.55, blue: 0.58),
    ]

    var body: some View {
        let metrics = DockGeometry.Metrics(appearance: appearance, rowMode: layout.rowMode)
        let icon: CGFloat = CGFloat(appearance.iconSize) * scale
        let unit: CGFloat = CGFloat(metrics.widgetUnit) * scale
        let gap: CGFloat = max(3, icon * 0.16)
        let pad: CGFloat = max(4, icon * 0.17)
        let tone = appearance.widgetTone.resolved(for: appearance.material)
        let appCount = min(12, layout.apps.count)
        let widgets = Array(layout.widgets.compactMap(\.widget).prefix(7))

        VStack(spacing: gap * 1.3) {
            HStack(alignment: .bottom, spacing: gap) {
                if layout.rowMode == .one { widgetTiles(widgets, unit: icon, gap: gap, tone: tone) }
                ForEach(0..<appCount, id: \.self) { i in
                    let item = layout.apps[i]
                    if item.content.isDivider {
                        Capsule().fill(Color.primary.opacity(0.25)).frame(width: 1, height: icon * 0.7)
                    } else {
                        SquircleShape()
                            .fill(LinearGradient(colors: [Self.iconPalette[i % Self.iconPalette.count].opacity(0.85),
                                                          Self.iconPalette[i % Self.iconPalette.count]],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(width: icon, height: icon)
                            .dockIconStyle(appearance.iconStyle, tint: appearance.tint, isDark: appearance.material == .dark)
                    }
                }
            }
            if layout.rowMode == .two && !widgets.isEmpty {
                HStack(spacing: gap) { widgetTiles(widgets, unit: unit, gap: gap, tone: tone) }
            }
        }
        .padding(pad)
        .background(GlassBackground(material: appearance.material, tint: appearance.tint,
                                    opacity: appearance.glassOpacity, cornerRadius: CGFloat(metrics.cornerRadius) * scale,
                                    reduceTransparency: appearance.reduceTransparency,
                                    increaseContrast: appearance.increaseContrast))
        .accessibilityElement()
        .accessibilityLabel("Preview of a \(appearance.material.displayName.lowercased()) dock with \(layout.rowMode == .two ? "two rows" : "one row")")
    }

    @ViewBuilder
    private func widgetTiles(_ widgets: [WidgetInstance], unit: CGFloat, gap: CGFloat, tone: WidgetTone) -> some View {
        ForEach(Array(widgets.enumerated()), id: \.offset) { _, w in
            let m = WidgetMetrics(unit: Double(unit), size: w.size, gap: Double(gap))
            WidgetToneBackground(tone: w.style.tone == .automatic ? tone : w.style.tone,
                                 accent: w.style.accent ?? .systemBlue, cornerRadius: CGFloat(m.cornerRadius))
                .frame(width: CGFloat(m.width), height: CGFloat(m.height))
        }
    }
}

/// A small "status pill" (Allowed / Not allowed …).
struct StatusPill: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .foregroundStyle(color)
    }
}
