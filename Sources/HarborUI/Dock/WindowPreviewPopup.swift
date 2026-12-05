import SwiftUI
import AppKit
import HarborCore
import HarborDesign

/// Loads an app's windows and their thumbnails for the preview pop-up.
///
/// Inspired by DockDoor's hover previews (GPL-3, ideas only): windows come from
/// the Accessibility API and images from ScreenCaptureKit via `WindowProviding`,
/// fetched off the main thread and filled in as they arrive.
@MainActor
final class WindowPreviewModel: ObservableObject {
    @Published private(set) var windows: [WindowInfo] = []
    @Published private(set) var thumbnails: [UInt32: NSImage] = [:]
    @Published private(set) var isLoading = true
    private var task: Task<Void, Never>?

    static let thumbnailSize = CGSize(width: 400, height: 256)

    func load(pid: Int32, provider: WindowProviding) {
        task?.cancel()
        isLoading = true
        task = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { provider.windows(forProcessID: pid) }.value
            guard let self, !Task.isCancelled else { return }
            // On-screen windows first, minimized last (the canvas puts them after a divider).
            self.windows = found.sorted { ($0.isMinimized ? 1 : 0, $0.title) < ($1.isMinimized ? 1 : 0, $1.title) }
            self.isLoading = false
            for window in self.windows.prefix(8) {
                if Task.isCancelled { return }
                if let data = await provider.thumbnail(for: window, maxSize: Self.thumbnailSize), let image = NSImage(data: data) {
                    self.thumbnails[window.windowID] = image
                }
            }
        }
    }

    func remove(_ window: WindowInfo) { windows.removeAll { $0.windowID == window.windowID } }

    deinit { task?.cancel() }
}

/// Glass pop-up with live window thumbnails above an app icon.
struct WindowPreviewPopup: View {
    let appName: String
    let pid: Int32
    let material: DockMaterial
    let provider: WindowProviding
    /// Without Accessibility there are no window titles; without Screen
    /// Recording no thumbnails. The pop-up says which is missing and asks for it.
    var permissions: PermissionsProviding? = nil
    let onDismiss: () -> Void
    /// The dock panel is key (⌃F3): ← → move between cards, Return brings a
    /// window forward, ⌘W/⌘M close/minimise it, Escape closes the pop-up.
    var keyboardFocus = false

    @StateObject private var model = WindowPreviewModel()
    @State private var hoveredWindow: UInt32?
    @State private var missing: [SystemPermission] = []
    @FocusState private var focusedIndex: Int?

    /// Canvas: one card carries the blue ring: the hovered one, else the frontmost.
    private func isSelected(_ window: WindowInfo, index: Int) -> Bool {
        if let hoveredWindow { return hoveredWindow == window.windowID }
        return index == 0 && !window.isMinimized
    }

    var body: some View {
        let palette = MaterialPalette.forMaterial(material)
        HarborPopover(material: material, cornerRadius: DesignTokens.Radius.previewPopover, padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                if !missing.isEmpty { permissionNotice(palette: palette) }
                // Canvas: the cards stand alone; the app name only labels the empty/loading states.
                if model.isLoading || model.windows.isEmpty {
                    Text(appName).font(DesignTokens.Typography.popoverTitle).padding(.horizontal, 2)
                        .accessibilityAddTraits(.isHeader)
                }
                if model.isLoading {
                    HStack { ProgressView().controlSize(.small); Text("Loading windows…").font(DesignTokens.Typography.popoverMeta) }
                        .foregroundStyle(palette.popoverSecondary)
                        .frame(width: 200, height: 60)
                } else if model.windows.isEmpty {
                    Text("No open windows").font(DesignTokens.Typography.popoverMeta).foregroundStyle(palette.popoverSecondary)
                        .frame(width: 200, height: 48)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(Array(model.windows.enumerated()), id: \.element.windowID) { index, window in
                                if index > 0, window.isMinimized, !model.windows[index - 1].isMinimized {
                                    Rectangle().fill(palette.popoverSeparator).frame(width: 1, height: 128)
                                }
                                WindowThumbnailCard(window: window, image: model.thumbnails[window.windowID], palette: palette,
                                                    isSelected: isSelected(window, index: index),
                                                    index: index, focus: $focusedIndex, keyboardFocus: keyboardFocus,
                                                    onHoverChange: { inside in
                                                        if inside { hoveredWindow = window.windowID }
                                                        else if hoveredWindow == window.windowID { hoveredWindow = nil }
                                                    },
                                                    onFocus: { provider.focus(window); onDismiss() },
                                                    onMinimize: { provider.minimize(window); model.remove(window) },
                                                    onClose: { provider.close(window); model.remove(window) })
                            }
                        }
                        .padding(3)
                    }
                    .frame(maxWidth: 3 * 214 + 20)
                }
            }
        }
        .onAppear {
            refreshMissing()
            model.load(pid: pid, provider: provider)
        }
        // Cards arrive after loading: focus the first one once they're there.
        .onChange(of: model.windows.count) { old, new in
            if keyboardFocus, old == 0, new > 0, focusedIndex == nil { Task { @MainActor in focusedIndex = 0 } }
        }
        .modifier(PopupKeyboard(count: model.windows.count, columns: max(1, model.windows.count), focus: $focusedIndex,
                                takesFocus: keyboardFocus && !model.windows.isEmpty,
                                onActivate: { i in provider.focus(model.windows[i]); onDismiss() }, onClose: onDismiss))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(appName) windows")
    }
}

extension WindowPreviewPopup {
    private func refreshMissing() {
        guard let permissions else { missing = []; return }
        missing = [SystemPermission.screenRecording, .accessibility].filter { permissions.state(of: $0) != .granted }
    }

    /// One line per missing permission, with a button that asks for it (or
    /// opens System Settings when macOS won't ask again).
    @ViewBuilder func permissionNotice(palette: MaterialPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(missing, id: \.self) { permission in
                HStack(spacing: 8) {
                    Image(systemName: permission == .screenRecording ? "rectangle.dashed.badge.record" : "hand.raised")
                        .foregroundStyle(.orange)
                    Text(permission == .screenRecording
                         ? "Allow Screen Recording to see what's in each window."
                         : "Allow Accessibility to see window titles and all windows.")
                        .font(DesignTokens.Typography.popoverMeta)
                        .foregroundStyle(palette.popoverSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Allow…") { request(permission) }
                        .controlSize(.small)
                }
            }
        }
        .frame(width: 420, alignment: .leading)
        .padding(.horizontal, 2)
    }

    private func request(_ permission: SystemPermission) {
        guard let permissions else { return }
        Task { @MainActor in
            let state = await permissions.request(permission)
            if state != .granted { permissions.openSystemSettings(for: permission) }
            refreshMissing()
            if state == .granted { model.load(pid: pid, provider: provider) }
        }
    }
}

struct WindowThumbnailCard: View {
    let window: WindowInfo
    let image: NSImage?
    let palette: MaterialPalette
    /// Draws the 3 pt blue selection ring.
    var isSelected: Bool = false
    /// Position in the pop-up, for its shared keyboard focus.
    let index: Int
    var focus: FocusState<Int?>.Binding
    /// Focusable without Full Keyboard Access while the dock has the keyboard (⌃F3).
    var keyboardFocus = false
    var onHoverChange: (Bool) -> Void = { _ in }
    let onFocus: () -> Void
    let onMinimize: () -> Void
    let onClose: () -> Void

    @State private var hovering = false
    private var keyboardFocused: Bool { focus.wrappedValue == index }
    private var selected: Bool { isSelected || hovering || keyboardFocused }

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                Group {
                    if let image {
                        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    } else {
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.thumbnail, style: .continuous)
                            .fill(palette.isDark ? Color.white.opacity(0.08) : Color.white)
                            .overlay {
                                // No snapshot yet (the window hasn't been on stage since Harbor started): the app's icon.
                                if let icon = NSRunningApplication(processIdentifier: window.processID)?.icon {
                                    Image(nsImage: icon).resizable().frame(width: 56, height: 56).opacity(0.85)
                                } else {
                                    Image(systemName: "macwindow").font(.system(size: 28)).foregroundStyle(palette.popoverSecondary)
                                }
                            }
                    }
                }
                .frame(width: 200, height: 128)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.thumbnail, style: .continuous))
                .opacity(window.isMinimized ? 0.6 : 1)
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.thumbnail, style: .continuous)
                        .strokeBorder(selected ? DesignTokens.Colors.previewSelection : Color.black.opacity(0.12), lineWidth: selected ? 3 : 0.5)
                )
                if hovering || keyboardFocused {
                    HStack(spacing: 6) {
                        TrafficLight(color: Color(red: 1, green: 0.37, blue: 0.34), symbol: "xmark", label: "Close window", action: onClose)
                        if !window.isMinimized {
                            TrafficLight(color: Color(red: 1, green: 0.74, blue: 0.18), symbol: "minus", label: "Minimize window", action: onMinimize)
                        }
                    }
                    .padding(7)
                }
                if window.isMinimized {
                    Text("Minimized").font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.55))).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(6)
                }
            }
            .frame(width: 200, height: 128)
            Text(window.title.isEmpty ? "Untitled" : window.title)
                .font(DesignTokens.Typography.previewTitle).lineLimit(1).truncationMode(.tail)
                .frame(width: 200)
        }
        .contentShape(Rectangle())
        .onHover { inside in hovering = inside; onHoverChange(inside) }
        .onTapGesture(perform: onFocus)
        // Keyboard (Tab with Keyboard navigation on): Return/Space brings the
        // window forward, ⌘W closes it, ⌘M minimises it.
        .focusable()
        .focused(focus, equals: index)
        .focusEffectDisabled()
        .onKeyPress(keys: [.return, .space]) { _ in onFocus(); return .handled }
        .onKeyPress(phases: .down) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            switch press.characters {
            case "w": onClose(); return .handled
            case "m": if !window.isMinimized { onMinimize(); return .handled }; return .ignored
            default: return .ignored
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(window.title.isEmpty ? "Untitled window" : window.title)
        .accessibilityValue(window.isMinimized ? "minimised" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onFocus)
        .accessibilityAction(named: "Close", onClose)
        .accessibilityAction(named: "Minimize", onMinimize)
    }
}

private struct TrafficLight: View {
    let color: Color
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Circle().fill(color).frame(width: 14, height: 14)
                .overlay(Image(systemName: symbol).font(.system(size: 7, weight: .black)).foregroundStyle(Color.black.opacity(0.55)))
                .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
