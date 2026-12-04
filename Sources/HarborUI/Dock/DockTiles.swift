import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HarborCore
import HarborSDK
import HarborDesign
import HarborPlatform

/// Everything a tile needs to draw itself; computed once per frame by `DockRootView`.
struct DockTileStyle {
    var appearance: DockAppearance
    var palette: MaterialPalette
    var metrics: DockGeometry.Metrics
    var position: DockPosition
    var isEditing: Bool
    var reduceMotion: Bool

    /// Direction "away from the screen edge" as a unit vector in SwiftUI coordinates.
    var awayFromEdge: CGVector {
        switch position { case .bottom: return CGVector(dx: 0, dy: -1); case .left: return CGVector(dx: 1, dy: 0); case .right: return CGVector(dx: -1, dy: 0) }
    }
    /// Alignment of content that hugs the screen edge.
    var edgeAlignment: Alignment {
        switch position { case .bottom: return .bottom; case .left: return .leading; case .right: return .trailing }
    }
    /// Icon size requested from the icon cache: large enough to stay crisp when magnified.
    var iconRenderSize: CGFloat { CGFloat(metrics.iconSize * (1 + appearance.magnification.amplitude)) }
}

// MARK: - App

struct DockAppTile: View {
    let entry: DockEntry
    let app: AppReference
    let size: CGFloat
    let style: DockTileStyle
    let launchStart: Date?
    let attentionStart: Date?

    var body: some View {
        let icon = IconProvider.shared.icon(for: app, size: style.iconRenderSize)
        let deco = DockIconDecorationMetrics(iconSize: Double(size))
        let badge = style.appearance.showBadges && !style.isEditing ? DockBadgeText.display(entry.decoration.badge) : nil
        BouncingContainer(launchStart: launchStart, attentionStart: attentionStart, iconSize: style.metrics.iconSize,
                          direction: style.awayFromEdge, disabled: style.reduceMotion) {
            AppIconView(image: icon, size: size)
                .dockIconStyle(style.appearance.iconStyle, tint: style.appearance.tint, isDark: style.palette.isDark)
                .overlay(alignment: .topTrailing) {
                    if let badge {
                        DockBadge(text: badge, iconSize: size)
                            .offset(x: CGFloat(deco.badgeOutset), y: -CGFloat(deco.badgeOutset))
                    }
                }
                .overlay {
                    if let p = entry.decoration.progress { ProgressRing(progress: p, iconSize: size) }
                }
                .overlay {
                    if entry.decoration.needsAttention && !style.reduceMotion { AttentionGlow(size: size) }
                }
        }
        .frame(width: size, height: size)
        .overlay(alignment: style.edgeAlignment) {
            if entry.decoration.isRunning && !style.isEditing {
                RunningIndicator(style: style.appearance.runningIndicator, color: style.palette.indicator,
                                 isActive: entry.decoration.isActive, position: style.position)
                    .offset(indicatorOffset)
            }
        }
    }

    private var indicatorOffset: CGSize {
        let d = CGFloat(style.metrics.indicatorOffset)
        switch style.position { case .bottom: return CGSize(width: 0, height: d); case .left: return CGSize(width: -d, height: 0); case .right: return CGSize(width: d, height: 0) }
    }
}

/// Applies launch/attention bounce offsets driven by a timeline.
struct BouncingContainer<Content: View>: View {
    let launchStart: Date?
    let attentionStart: Date?
    let iconSize: Double
    let direction: CGVector
    let disabled: Bool
    @ViewBuilder let content: () -> Content

    /// Launch bounces stop after this long even if the app never reports "launched".
    /// Rounded up to a whole hop so the icon lands instead of snapping.
    static var launchTimeout: TimeInterval { BounceAnimation.landingTime(stopRequestedAt: 12) }

    var body: some View {
        if disabled || (launchStart == nil && attentionStart == nil) {
            content()
        } else {
            TimelineView(.animation) { timeline in
                let amount = offset(at: timeline.date)
                content().offset(x: direction.dx * amount, y: direction.dy * amount)
            }
        }
    }

    private func offset(at date: Date) -> CGFloat {
        if let s = launchStart {
            let e = date.timeIntervalSince(s)
            if e < Self.launchTimeout { return CGFloat(BounceAnimation.offset(elapsed: e, iconSize: iconSize, style: .launch)) }
        }
        if let s = attentionStart {
            return CGFloat(BounceAnimation.offset(elapsed: date.timeIntervalSince(s), iconSize: iconSize, style: .attention))
        }
        return 0
    }
}

struct RunningIndicator: View {
    let style: RunningIndicatorStyle
    let color: Color
    let isActive: Bool
    let position: DockPosition

    var body: some View {
        switch style {
        case .dot:
            let d = CGFloat(DockIconDecorationMetrics.indicatorDiameter)
            Circle().fill(color).frame(width: d, height: d)
        case .line:
            Capsule().fill(color)
                .frame(width: position.isVertical ? 3 : (isActive ? 16 : 10), height: position.isVertical ? (isActive ? 16 : 10) : 3)
        case .glow:
            Ellipse().fill(color.opacity(0.9)).frame(width: position.isVertical ? 6 : 18, height: position.isVertical ? 18 : 6)
                .blur(radius: 3)
        case .none:
            EmptyView()
        }
    }
}

/// Red count pill at the icon's top-trailing corner (canvas: 32 % tall,
/// 19 % type, 7 % side padding, `0 1px 3px` shadow).
struct DockBadge: View {
    let text: String
    let iconSize: CGFloat
    var body: some View {
        let m = DockIconDecorationMetrics(iconSize: Double(iconSize))
        let shadow = DesignTokens.Shadow.badge
        Text(text)
            .font(DesignTokens.Typography.badge(iconSize: iconSize))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, CGFloat(m.badgeHorizontalPadding))
            .frame(minWidth: CGFloat(m.badgeDiameter), minHeight: CGFloat(m.badgeDiameter))
            .background(Capsule().fill(DesignTokens.Colors.badge))
            .shadow(color: shadow.color, radius: shadow.radius, x: 0, y: shadow.y)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// Circular progress over an icon (exports, installs). Canvas (LiveDock, 56 pt
/// icon): 22.5 pt disc of black 45 %, 3 pt white-30 % track, white arc.
struct ProgressRing: View {
    let progress: Double
    let iconSize: CGFloat
    var body: some View {
        let m = DockIconDecorationMetrics(iconSize: Double(iconSize))
        let line = CGFloat(m.progressRingLineWidth)
        ZStack {
            Circle().fill(Color.black.opacity(0.45))
            Circle().stroke(Color.white.opacity(0.3), lineWidth: line)
            Circle().trim(from: 0, to: CGFloat(progress.clamped(to: 0...1)))
                .stroke(Color.white, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: CGFloat(m.progressRingDiameter), height: CGFloat(m.progressRingDiameter))
        .animation(.linear(duration: 0.5), value: progress)
        .accessibilityHidden(true)
    }
}

/// Bar progress along the bottom of an icon (downloads on a stack). Canvas:
/// 7 pt side insets, 5 pt from the bottom, 6 pt tall, black-35 % track.
struct ProgressBar: View {
    let progress: Double
    let iconSize: CGFloat
    var body: some View {
        let m = DockIconDecorationMetrics(iconSize: Double(iconSize))
        let width = CGFloat(m.progressBarWidth)
        let height = CGFloat(DockIconDecorationMetrics.progressBarHeight)
        ZStack(alignment: .leading) {
            Capsule().fill(Color.black.opacity(0.35))
            Capsule().fill(Color.white).frame(width: max(height, width * CGFloat(progress.clamped(to: 0...1))))
        }
        .frame(width: width, height: height)
        .clipShape(Capsule())
        .padding(.bottom, CGFloat(m.progressBarBottomInset))
        .animation(.linear(duration: 0.5), value: progress)
        .accessibilityHidden(true)
    }
}

/// Soft orange glow that pulses while an app asks for attention.
struct AttentionGlow: View {
    let size: CGFloat
    @State private var on = false
    var body: some View {
        SquircleShape()
            .stroke(DesignTokens.Colors.attention.opacity(on ? 0.9 : 0), lineWidth: 4)
            .shadow(color: DesignTokens.Colors.attention.opacity(on ? 0.7 : 0), radius: 12)
            .frame(width: size, height: size)
            .onAppear { withAnimation(.easeInOut(duration: 0.6).repeatCount(6, autoreverses: true)) { on = true } }
            .allowsHitTesting(false)
    }
}

// MARK: - Folder, stack, trash, divider

/// A folder of apps: a frosted-glass icon tile with a 3 × 3 grid of mini icons
/// (canvas AppIcon "folder": white 32 % over a blur, 13 % padding, 4.5 % gaps).
struct DockFolderTile: View {
    let folder: AppFolder
    let size: CGFloat
    let style: DockTileStyle

    var body: some View {
        let m = DockIconDecorationMetrics(iconSize: Double(size))
        let shape = SquircleShape()
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow, appearanceName: .aqua)
                .clipShape(shape)
            shape.fill(Color.white.opacity(0.32))
            shape.strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5)
            if folder.apps.isEmpty {
                Image(systemName: folder.symbolName ?? "folder").font(.system(size: size * 0.36, weight: .medium))
                    .foregroundStyle(style.palette.isDark ? Color.white : Color.black.opacity(0.55))
            } else {
                miniGrid(m)
            }
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .shadow(color: .black.opacity(DockIconDecorationMetrics.shadowOpacity), radius: CGFloat(m.shadowRadius), x: 0, y: CGFloat(m.shadowY))
    }

    private func miniGrid(_ m: DockIconDecorationMetrics) -> some View {
        let cell = CGFloat(m.folderCell)
        let gap = CGFloat(m.folderGap)
        let apps = Array(folder.apps.prefix(9))
        return VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { c in
                        let i = r * 3 + c
                        if i < apps.count {
                            AppIconView(image: IconProvider.shared.icon(for: apps[i], size: cell * 2), size: cell)
                                .dockIconStyle(style.appearance.iconStyle, tint: style.appearance.tint, isDark: style.palette.isDark)
                        } else {
                            Color.clear.frame(width: cell, height: cell)
                        }
                    }
                }
            }
        }
        .padding(CGFloat(m.folderPadding))
        .frame(width: size, height: size, alignment: .topLeading)
    }
}

struct DockStackTile: View {
    let stack: FileStack
    let size: CGFloat
    let style: DockTileStyle
    let progress: Double?

    var body: some View {
        let path = (stack.path as NSString).expandingTildeInPath
        AppIconView(image: IconProvider.shared.icon(forFile: path, size: style.iconRenderSize), size: size)
            .dockIconStyle(style.appearance.iconStyle, tint: style.appearance.tint, isDark: style.palette.isDark)
            .overlay(alignment: .bottom) {
                if let progress { ProgressBar(progress: progress, iconSize: size) }
            }
    }
}

struct DockTrashTile: View {
    let isFull: Bool
    let size: CGFloat
    var body: some View {
        let name = isFull ? NSImage.trashFullName : NSImage.trashEmptyName
        let image = NSImage(named: name) ?? NSWorkspace.shared.icon(for: .folder)
        AppIconView(image: image, size: size)
    }
}

struct DockDividerView: View {
    let length: CGFloat
    let color: Color
    let vertical: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 1).fill(color)
            .frame(width: vertical ? length : 1, height: vertical ? 1 : length)
            .accessibilityHidden(true)
    }
}

/// Generic tile for extension-provided dock items without a custom view.
struct DockSymbolTile: View {
    let symbol: String
    let size: CGFloat
    var body: some View {
        SymbolIconView(symbolName: symbol, colors: [Color(rgba: .systemIndigo), Color(rgba: .systemPurple)], size: size)
    }
}

// MARK: - Edit mode chrome

/// Edit-mode tilt, as on the canvas: a fixed −1.3° / +1.3° alternating per
/// item (eased in over 0.2 s). Unless Reduce Motion is on, the tilt also
/// "breathes" by a fraction of a degree so the dock reads as editable; the
/// fixed tilt alone stays under Reduce Motion (it does not move).
struct Wiggle: ViewModifier {
    let isOn: Bool
    let phase: Int
    let reduceMotion: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if isOn && !reduceMotion {
            TimelineView(.animation) { t in
                content.rotationEffect(.degrees(DockIconDecorationMetrics.wiggleAngle(
                    index: phase, time: t.date.timeIntervalSinceReferenceDate, animated: true)))
            }
        } else {
            content
                .rotationEffect(.degrees(isOn ? DockIconDecorationMetrics.wiggleTilt(index: phase) : 0))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isOn)
        }
    }
}

/// Edit-mode remove control (canvas: 20 pt graphite circle, 6 × 1.5 pt bar).
struct RemoveBadgeButton: View {
    let label: String
    let action: () -> Void
    var body: some View {
        let d = CGFloat(DockIconDecorationMetrics.removeButtonDiameter)
        let shadow = DesignTokens.Shadow.removeButton
        Button(action: action) {
            Circle().fill(DesignTokens.Colors.removeButton)
                .overlay(Capsule().fill(Color.white).frame(width: 7.5, height: 1.5))
                .frame(width: d, height: d)
                .shadow(color: shadow.color, radius: shadow.radius, x: 0, y: shadow.y)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(label)")
    }
}
