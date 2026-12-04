import SwiftUI
import AppKit
import HarborCore
import HarborDesign
import HarborPlatform

// MARK: - Folder

/// Pop-up grid of a user folder's apps (canvas: 316 pt wide, 4 columns, 52 pt icons).
struct FolderPopup: View {
    let folder: AppFolder
    let material: DockMaterial
    let runningApps: [RunningAppInfo]
    let onOpen: (AppReference) -> Void
    let onRemoveApp: ((AppReference) -> Void)?
    /// The dock panel is key: arrows move between apps, Return opens, Escape closes.
    var keyboardFocus = false
    var onClose: () -> Void = {}

    private let iconSize: CGFloat = 52
    @FocusState private var focusedIndex: Int?

    var body: some View {
        let palette = MaterialPalette.forMaterial(material)
        HarborPopover(material: material, cornerRadius: DesignTokens.Radius.folderPopover, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(folder.name).font(DesignTokens.Typography.popoverTitle)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("\(folder.apps.count) \(folder.apps.count == 1 ? "item" : "items")")
                        .font(DesignTokens.Typography.popoverMeta).foregroundStyle(palette.popoverSecondary)
                }
                .padding(.horizontal, 4)
                if folder.apps.isEmpty {
                    Text("Drag apps here to add them.")
                        .font(DesignTokens.Typography.popoverMeta).foregroundStyle(palette.popoverSecondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                } else if folder.apps.count > Self.maxUnscrolledApps {
                    // The dock panel leaves ~440 pt above the icons; a tall grid
                    // would be clipped at the panel's top, so it scrolls instead.
                    ScrollView { grid(palette: palette) }
                        .frame(maxHeight: 344)
                } else {
                    grid(palette: palette)
                }
            }
            .frame(width: 284)
            // Canvas padding is 16 16 14.
            .padding(.bottom, -2)
        }
        .modifier(PopupKeyboard(count: folder.apps.count, columns: 4, focus: $focusedIndex, takesFocus: keyboardFocus,
                                onActivate: { i in onOpen(folder.apps[i]) }, onClose: onClose))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(folder.name) folder")
    }

    /// Four rows of four (about 344 pt) fit without scrolling.
    static let maxUnscrolledApps = 16

    private func grid(palette: MaterialPalette) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 14) {
            ForEach(Array(folder.apps.enumerated()), id: \.element.key) { index, app in
                let running = runningApps.contains(where: { $0.matches(app) })
                Button { onOpen(app) } label: {
                    VStack(spacing: 6) {
                        AppIconView(image: IconProvider.shared.icon(for: app, size: iconSize * 2), size: iconSize)
                            .overlay(alignment: .bottom) {
                                if running {
                                    Circle().fill(palette.popoverForeground.opacity(0.6)).frame(width: 4, height: 4).offset(y: 6)
                                }
                            }
                        Text(app.displayName).font(DesignTokens.Typography.popoverItem).lineLimit(1).truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PopupItemButtonStyle())
                .popupFocusItem(index, focus: $focusedIndex, enabled: keyboardFocus, cornerRadius: DesignTokens.Radius.popupRow)
                .contextMenu {
                    Button("Open") { onOpen(app) }
                    if let onRemoveApp { Button("Remove from Folder", role: .destructive) { onRemoveApp(app) } }
                }
                .accessibilityLabel(app.displayName)
                .accessibilityValue(running ? "running" : "")
                .accessibilityActions {
                    if let onRemoveApp { Button("Remove from Folder") { onRemoveApp(app) } }
                }
            }
        }
    }
}

// MARK: - Stack

/// Loads a stack's files when the pop-up opens and keeps them fresh.
@MainActor
final class StackContentsModel: ObservableObject {
    @Published private(set) var entries: [FileEntry] = []
    @Published private(set) var error: String?
    private var subscription: HarborSubscription?

    func load(_ stack: FileStack, provider: FileStackProviding) {
        do { entries = Array(try provider.contents(of: stack).prefix(stack.maxItems)); error = nil }
        catch { self.error = "Can't read \(stack.name)."; entries = [] }
        subscription = provider.subscribe(to: stack) { [weak self] files in
            Task { @MainActor in self?.entries = Array(files.prefix(stack.maxItems)) }
        }
    }
}

/// Downloads-style stack pop-up: fan, grid or list (canvas: 272 pt list).
struct StackPopup: View {
    let stack: FileStack
    let material: DockMaterial
    let provider: FileStackProviding
    let onOpenFile: (FileEntry) -> Void
    let onOpenFolder: () -> Void
    let onReveal: (FileEntry) -> Void
    /// The dock panel is key: arrows move between files, Return opens, Escape closes.
    var keyboardFocus = false
    var onClose: () -> Void = {}

    @StateObject private var model = StackContentsModel()
    @FocusState private var focusedIndex: Int?

    /// Files the current layout shows, in reading order (keyboard indices).
    private var shownEntries: [FileEntry] {
        switch display {
        case .fan: return Array(model.entries.prefix(10))
        case .grid: return model.entries
        default: return Array(model.entries.prefix(12))
        }
    }

    private var display: StackDisplay {
        if stack.display != .automatic { return stack.display }
        return model.entries.count > 9 ? .grid : .list
    }

    var body: some View {
        let palette = MaterialPalette.forMaterial(material)
        Group {
            if display == .fan {
                fan(palette: palette)
            } else {
                HarborPopover(material: material, cornerRadius: DesignTokens.Radius.stackPopover, padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(stack.name).font(DesignTokens.Typography.popoverTitle).padding(.horizontal, 6).padding(.top, 2)
                            .accessibilityAddTraits(.isHeader)
                        content(palette: palette)
                        // Canvas footer: 1 pt hairline, 10 pt above the link, 6/2 pt margins.
                        Rectangle().fill(palette.popoverSeparator).frame(height: 1)
                            .padding(.horizontal, 6).padding(.top, -2)
                        Button(action: onOpenFolder) {
                            Text("Open \(stack.name)").font(DesignTokens.Typography.link).foregroundStyle(palette.link)
                        }
                        .buttonStyle(.plain).padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 2)
                    }
                    .frame(width: display == .grid ? 336 : 248)
                }
            }
        }
        .onAppear { model.load(stack, provider: provider) }
        .modifier(PopupKeyboard(count: shownEntries.count, columns: display == .grid ? 4 : 1, focus: $focusedIndex,
                                takesFocus: keyboardFocus, upMovesForward: display == .fan,
                                onActivate: { i in onOpenFile(shownEntries[i]) }, onClose: onClose))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(stack.name) stack")
    }

    @ViewBuilder private func content(palette: MaterialPalette) -> some View {
        if let error = model.error {
            Text(error).font(DesignTokens.Typography.popoverMeta).foregroundStyle(palette.popoverSecondary).padding(6)
        } else if model.entries.isEmpty {
            Text("No items").font(DesignTokens.Typography.popoverMeta).foregroundStyle(palette.popoverSecondary)
                .frame(maxWidth: .infinity, minHeight: 60)
        } else if display == .grid {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 10) {
                    ForEach(Array(model.entries.enumerated()), id: \.element.id) { index, file in
                        Button { onOpenFile(file) } label: {
                            VStack(spacing: 4) {
                                AppIconView(image: IconProvider.shared.icon(forFile: file.path, size: 96), size: 48)
                                Text(file.name).font(DesignTokens.Typography.popoverItem).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PopupItemButtonStyle())
                        .popupFocusItem(index, focus: $focusedIndex, enabled: keyboardFocus, cornerRadius: DesignTokens.Radius.popupRow)
                        .contextMenu { fileMenu(file) }
                        .onDrag { NSItemProvider(object: URL(fileURLWithPath: file.path) as NSURL) }
                        .modifier(FileAccessibility(file: file, onReveal: onReveal))
                    }
                }
                .padding(4)
            }
            .frame(maxHeight: 320)
        } else {
            // Scrolls past ~7 rows: twelve 46 pt rows plus title and footer would
            // be taller than the room the dock panel leaves above the icons.
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.entries.prefix(12).enumerated()), id: \.element.id) { index, file in
                        Button { onOpenFile(file) } label: {
                            HStack(spacing: 10) {
                                AppIconView(image: IconProvider.shared.icon(forFile: file.path, size: 68), size: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(file.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                    Text(StackPopup.meta(for: file)).font(.system(size: 11)).foregroundStyle(palette.popoverSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(6)
                            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.popupRow, style: .continuous))
                        }
                        .buttonStyle(PopupItemButtonStyle())
                        .popupFocusItem(index, focus: $focusedIndex, enabled: keyboardFocus, cornerRadius: DesignTokens.Radius.popupRow)
                        .contextMenu { fileMenu(file) }
                        .onDrag { NSItemProvider(object: URL(fileURLWithPath: file.path) as NSURL) }
                        .modifier(FileAccessibility(file: file, onReveal: onReveal))
                    }
                }
            }
            .frame(maxHeight: 320)
        }
    }

    /// Classic macOS fan (States board, "Stack open"): files rise in an arc
    /// beside the stack, newest nearest the dock, each tilted a little more.
    /// Thumbnails sit on the stack side with a dark label capsule beyond them.
    private func fan(palette: MaterialPalette) -> some View {
        let files = Array(model.entries.prefix(10))
        return VStack(alignment: .trailing, spacing: CGFloat(StackFanGeometry.rowPitch - StackFanGeometry.thumbnailSize)) {
            Button(action: onOpenFolder) {
                Label("Open in Finder", systemImage: "arrow.up.forward.app")
                    .font(DesignTokens.Typography.link)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(palette.popoverBackground))
            }
            .buttonStyle(.plain)
            ForEach(Array(files.enumerated().reversed()), id: \.element.id) { index, file in
                fanRow(file, geometry: StackFanGeometry.item(index))
                    .popupFocusItem(index, focus: $focusedIndex, enabled: keyboardFocus, cornerRadius: DesignTokens.Radius.fanLabel)
            }
        }
        .padding(8)
    }

    private func fanRow(_ file: FileEntry, geometry g: StackFanGeometry.Item) -> some View {
        let thumb = CGFloat(StackFanGeometry.thumbnailSize)
        return Button { onOpenFile(file) } label: {
            HStack(spacing: 8) {
                Text(file.name).font(DesignTokens.Typography.fanLabel).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: DesignTokens.Radius.fanLabel, style: .continuous)
                        .fill(DesignTokens.Colors.fanLabel))
                    .foregroundStyle(.white)
                AppIconView(image: IconProvider.shared.icon(forFile: file.path, size: thumb * 2), size: thumb)
                    .shadow(color: .black.opacity(0.28), radius: 5, x: 0, y: 4)
            }
        }
        .buttonStyle(.plain)
        .rotationEffect(.degrees(g.rotationDegrees), anchor: .trailing)
        .offset(x: -CGFloat(g.shift))
        .contextMenu { fileMenu(file) }
        .modifier(FileAccessibility(file: file, onReveal: onReveal))
    }

    @ViewBuilder private func fileMenu(_ file: FileEntry) -> some View {
        Button("Open") { onOpenFile(file) }
        Button("Show in Finder") { onReveal(file) }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(file.path, forType: .string)
        }
    }

    static func meta(for file: FileEntry) -> String {
        var parts: [String] = []
        if !file.isDirectory { parts.append(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)) }
        if let d = file.dateAdded ?? file.dateModified {
            let f = RelativeDateTimeFormatter(); f.unitsStyle = .short
            parts.append(f.localizedString(for: d, relativeTo: Date()))
        }
        return parts.joined(separator: " · ")
    }
}

/// A stack file for VoiceOver: its name, size and age as the value, and
/// Show in Finder as an action (the context menu isn't reachable otherwise).
private struct FileAccessibility: ViewModifier {
    let file: FileEntry
    let onReveal: (FileEntry) -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(file.name)
            .accessibilityValue(StackPopup.meta(for: file))
            .accessibilityAction(named: "Show in Finder") { onReveal(file) }
    }
}

/// Subtle highlight on hover/press for pop-up rows and cells.
struct PopupItemButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PopupItemButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct PopupItemButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    @State private var hovering = false

    var body: some View {
        label
            .background(RoundedRectangle(cornerRadius: DesignTokens.Radius.popupRow, style: .continuous)
                .fill(Color.primary.opacity(isPressed ? 0.14 : (hovering ? 0.07 : 0))))
            .onHover { hovering = $0 }
    }
}
