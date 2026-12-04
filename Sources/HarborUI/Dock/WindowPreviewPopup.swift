import SwiftUI
import AppKit
import HarborCore
import HarborDesign
import HarborPlatform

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
    let onDismiss: () -> Void

    @StateObject private var model = WindowPreviewModel()

    var body: some View {
        let palette = MaterialPalette.forMaterial(material)
        HarborPopover(material: material, cornerRadius: DesignTokens.Radius.previewPopover, padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text(appName).font(DesignTokens.Typography.popoverTitle).padding(.horizontal, 2)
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
        .onAppear { model.load(pid: pid, provider: provider) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(appName) windows")
    }
}

struct WindowThumbnailCard: View {
    let window: WindowInfo
    let image: NSImage?
    let palette: MaterialPalette
    let onFocus: () -> Void
    let onMinimize: () -> Void
    let onClose: () -> Void

    @State private var hovering = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                Group {
                    if let image {
                        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    } else {
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.thumbnail, style: .continuous)
                            .fill(palette.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                            .overlay(Image(systemName: "macwindow").font(.system(size: 28)).foregroundStyle(palette.popoverSecondary))
                    }
                }
                .frame(width: 200, height: 128)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.thumbnail, style: .continuous))
                .opacity(window.isMinimized ? 0.6 : 1)
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.thumbnail, style: .continuous)
                        .strokeBorder(hovering ? DesignTokens.Colors.accent : Color.black.opacity(0.12), lineWidth: hovering ? 3 : 0.5)
                )
                if hovering {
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
                .font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.tail)
                .frame(width: 200)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onFocus)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(window.title.isEmpty ? "Untitled window" : window.title)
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
