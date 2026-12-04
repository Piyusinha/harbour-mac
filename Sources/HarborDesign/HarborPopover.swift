import SwiftUI
import HarborCore
import HarborSDK

/// Glass container for dock pop-ups (folders, stacks, window previews, menus).
public struct HarborPopover<Content: View>: View {
    public var material: DockMaterial
    public var cornerRadius: CGFloat
    public var padding: CGFloat
    private let content: Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(material: DockMaterial = .light, cornerRadius: CGFloat = DesignTokens.Radius.folderPopover,
                padding: CGFloat = DesignTokens.Spacing.l, @ViewBuilder content: () -> Content) {
        self.material = material; self.cornerRadius = cornerRadius; self.padding = padding
        self.content = content()
    }

    private var palette: MaterialPalette { .forMaterial(material) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }

    public var body: some View {
        content
            .padding(padding)
            .foregroundStyle(palette.popoverForeground)
            .environment(\.colorScheme, palette.colorScheme)
            .background {
                ZStack {
                    if reduceTransparency {
                        shape.fill(palette.isDark ? Color(white: 0.14) : Color(white: 0.97))
                    } else {
                        VisualEffectBackground(material: .popover, blendingMode: .behindWindow,
                                               appearanceName: palette.isDark ? .darkAqua : .aqua)
                            .clipShape(shape)
                        shape.fill(palette.popoverBackground)
                    }
                    shape.strokeBorder(palette.popoverBorder, lineWidth: 1)
                }
                .shadow(color: DesignTokens.Shadow.popover.color, radius: DesignTokens.Shadow.popover.radius, x: 0, y: DesignTokens.Shadow.popover.y)
            }
    }
}

/// Small glass capsule tooltip shown above hovered icons.
public struct HarborTooltip: View {
    public var text: String
    public var material: DockMaterial
    public init(_ text: String, material: DockMaterial = .light) { self.text = text; self.material = material }

    public var body: some View {
        let p = MaterialPalette.forMaterial(material)
        Text(text)
            .font(DesignTokens.Typography.tooltip)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(p.tooltipForeground)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.tooltip, style: .continuous)
                    .fill(p.tooltipBackground)
                    .shadow(color: .black.opacity(0.18), radius: 7, x: 0, y: 4)
            )
            .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.tooltip, style: .continuous).strokeBorder(Color.white.opacity(0.4), lineWidth: 0.5))
            .fixedSize()
            .allowsHitTesting(false)
    }
}
