import SwiftUI
import AppKit
import HarborCore
import HarborDesign
import HarborPlatform

// MARK: - Tile

/// The overflow stack: running apps that didn't fit, drawn as a live pile of
/// their own icons (most recently used on top) on a glass squircle, with a count.
/// The pile changes as apps open, quit and move in or out of the dock.
struct DockAppOverflowTile: View {
    let overflow: AppOverflow
    let size: CGFloat
    let style: DockTileStyle
    let badge: String?

    /// Back to front: the third most recent app at the back, the most recent in front.
    private var pile: [AppReference] { Array(overflow.apps.prefix(3).reversed()) }

    var body: some View {
        let m = DockIconDecorationMetrics(iconSize: Double(size))
        let shape = SquircleShape()
        let count = overflow.apps.count
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow,
                                   appearanceName: style.palette.isDark ? .darkAqua : .aqua)
                .clipShape(shape)
            shape.fill(style.palette.isDark ? Color.white.opacity(0.10) : Color.white.opacity(0.32))
            shape.strokeBorder(Color.white.opacity(style.palette.isDark ? 0.22 : 0.5), lineWidth: 0.5)
            ZStack {
                ForEach(Array(pile.enumerated()), id: \.element.key) { index, app in
                    let depth = pile.count - 1 - index          // 0 = front
                    let icon = size * (depth == 0 ? 0.56 : 0.48)
                    AppIconView(image: IconProvider.shared.icon(for: app, size: icon * 2), size: icon)
                        .dockIconStyle(style.appearance.iconStyle, tint: style.appearance.tint, isDark: style.palette.isDark)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .rotationEffect(.degrees(Self.tilt(depth: depth, count: pile.count)))
                        .offset(x: Self.shift(depth: depth, count: pile.count) * size, y: depth == 0 ? size * 0.05 : -size * 0.06)
                        .transition(.asymmetric(insertion: .scale(scale: 0.4).combined(with: .opacity),
                                                removal: .opacity))
                }
            }
            .offset(y: size * 0.02)
            .animation(style.reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.78), value: pile.map(\.key))
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if count > 3 {
                Text("+\(count - 3)")
                    .font(.system(size: max(8, size * 0.19), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, size * 0.07).padding(.vertical, size * 0.02)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .offset(x: size * 0.04, y: size * 0.04)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let badge {
                DockBadge(text: badge, iconSize: size)
                    .offset(x: CGFloat(m.badgeOutset), y: -CGFloat(m.badgeOutset))
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(DockIconDecorationMetrics.shadowOpacity), radius: CGFloat(m.shadowRadius), x: 0, y: CGFloat(m.shadowY))
        .accessibilityHidden(true)
    }

    /// Back icons fan out to the sides, like cards held in a hand.
    static func tilt(depth: Int, count: Int) -> Double {
        guard count > 1, depth > 0 else { return 0 }
        return depth == 1 ? -16 : 16
    }

    static func shift(depth: Int, count: Int) -> CGFloat {
        guard count > 1, depth > 0 else { return 0 }
        return depth == 1 ? -0.19 : 0.19
    }
}

// MARK: - Fan

/// Where each app sits in the fan: rising in an arc from the stack, curving
/// away to the right and tilting a little more each step (the classic macOS
/// stack fan, for app icons).
enum AppFanGeometry {
    static let iconSize: CGFloat = 44
    static let pitch: CGFloat = 54
    /// Radius of the arc the icons follow; larger is flatter.
    static let radius: CGFloat = 1250
    static let labelWidth: CGFloat = 170
    /// Above this many apps the pop-up is a grid instead.
    static let maxFanItems = 11

    static func rise(_ i: Int) -> CGFloat { CGFloat(i) * pitch }
    static func shift(_ i: Int) -> CGFloat {
        let y = rise(i)
        return radius - (radius * radius - y * y).squareRoot()
    }
    static func tilt(_ i: Int) -> Double { Double(asin(min(1, rise(i) / radius))) * 180 / .pi * 0.45 }

    /// Frame the fan needs, symmetric about the stack so the icon column starts on it.
    static func size(count: Int) -> CGSize {
        let n = max(1, count)
        let halfWidth = shift(n - 1) + iconSize / 2 + 10 + labelWidth + 8
        return CGSize(width: 2 * halfWidth, height: rise(n - 1) + iconSize + 16)
    }
}

/// The overflow stack opened: running apps in an arc above the stack (bottom
/// dock), or a grid for side docks and long lists. Click brings an app forward.
struct AppOverflowPopup: View {
    let overflow: AppOverflow
    let material: DockMaterial
    let position: DockPosition
    let runningApps: [RunningAppInfo]
    let badges: [String: String]
    let reduceMotion: Bool
    let onOpen: (AppReference) -> Void
    let onKeepInDock: (AppReference) -> Void
    let onQuit: (AppReference) -> Void
    var keyboardFocus = false
    var onClose: () -> Void = {}

    @State private var appeared = false
    @State private var hovered: String?
    @FocusState private var focusedIndex: Int?

    private var usesFan: Bool { position == .bottom && overflow.apps.count <= AppFanGeometry.maxFanItems }

    var body: some View {
        Group {
            if usesFan {
                fan
            } else {
                FolderPopup(folder: AppFolder(name: "Open Apps", apps: overflow.apps), material: material,
                            runningApps: runningApps, onOpen: onOpen, onRemoveApp: nil,
                            keyboardFocus: keyboardFocus, onClose: onClose)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("More open apps")
    }

    private var fan: some View {
        let apps = overflow.apps
        let frame = AppFanGeometry.size(count: apps.count)
        return ZStack(alignment: .bottom) {
            ForEach(Array(apps.enumerated()), id: \.element.key) { index, app in
                fanItem(app, index: index)
                    // The icon's centre sits on the column through the stack, shifted along the arc.
                    .offset(x: AppFanGeometry.shift(index) - (AppFanGeometry.labelWidth + 10) / 2,
                            y: -(appeared ? AppFanGeometry.rise(index) : 0) - 8)
                    .opacity(appeared ? 1 : 0)
                    .scaleEffect(appeared ? 1 : 0.5, anchor: .bottom)
                    .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.8)
                        .delay(Double(index) * 0.018), value: appeared)
                    .popupFocusItem(index, focus: $focusedIndex, enabled: keyboardFocus, cornerRadius: DesignTokens.Radius.fanLabel)
                    .zIndex(Double(apps.count - index))
            }
        }
        .frame(width: frame.width, height: frame.height, alignment: .bottom)
        .onAppear { appeared = true }
        .modifier(PopupKeyboard(count: apps.count, columns: 1, focus: $focusedIndex, takesFocus: keyboardFocus,
                                upMovesForward: true, onActivate: { i in onOpen(apps[i]) }, onClose: onClose))
    }

    private func fanItem(_ app: AppReference, index: Int) -> some View {
        let s = AppFanGeometry.iconSize
        let isHovered = hovered == app.key
        let badge = badges[app.bundleIdentifier ?? app.path ?? ""].flatMap(DockBadgeText.display)
        return Button { onOpen(app) } label: {
            HStack(spacing: 10) {
                Text(app.displayName)
                    .font(DesignTokens.Typography.fanLabel).lineLimit(1).truncationMode(.tail)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: DesignTokens.Radius.fanLabel, style: .continuous)
                        .fill(isHovered ? Color.accentColor : DesignTokens.Colors.fanLabel))
                    .foregroundStyle(.white)
                    .frame(width: AppFanGeometry.labelWidth, alignment: .trailing)
                AppIconView(image: IconProvider.shared.icon(for: app, size: s * 2), size: s)
                    .overlay(alignment: .topTrailing) {
                        if let badge { DockBadge(text: badge, iconSize: s).offset(x: 6, y: -6) }
                    }
                    .shadow(color: .black.opacity(0.3), radius: 5, x: 0, y: 4)
                    .scaleEffect(isHovered ? 1.1 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rotationEffect(.degrees(AppFanGeometry.tilt(index)), anchor: .trailing)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { if inside { hovered = app.key } else if hovered == app.key { hovered = nil } }
        }
        .contextMenu {
            Text(app.displayName)
            Button("Keep in Dock") { onKeepInDock(app) }
            Divider()
            Button("Quit") { onQuit(app) }
        }
        .accessibilityLabel(app.displayName)
        .accessibilityValue(badge.map { "running, \($0) notifications" } ?? "running")
        .accessibilityAction(named: "Keep in Dock") { onKeepInDock(app) }
        .accessibilityAction(named: "Quit") { onQuit(app) }
    }
}
