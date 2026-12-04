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

    private let iconSize: CGFloat = 52

    var body: some View {
        let palette = MaterialPalette.forMaterial(material)
        HarborPopover(material: material, cornerRadius: DesignTokens.Radius.folderPopover, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(folder.name).font(DesignTokens.Typography.popoverTitle)
                    Spacer()
                    Text("\(folder.apps.count) \(folder.apps.count == 1 ? "item" : "items")")
                        .font(DesignTokens.Typography.popoverMeta).foregroundStyle(palette.popoverSecondary)
                }
                .padding(.horizontal, 4)
                if folder.apps.isEmpty {
                    Text("Drag apps here to add them.")
                        .font(DesignTokens.Typography.popoverMeta).foregroundStyle(palette.popoverSecondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 14) {
                        ForEach(folder.apps, id: \.key) { app in
                            Button { onOpen(app) } label: {
                                VStack(spacing: 6) {
                                    AppIconView(image: IconProvider.shared.icon(for: app, size: iconSize * 2), size: iconSize)
                                        .overlay(alignment: .bottom) {
                                            if runningApps.contains(where: { $0.matches(app) }) {
                                                Circle().fill(palette.popoverForeground.opacity(0.6)).frame(width: 4, height: 4).offset(y: 6)
                                            }
                                        }
                                    Text(app.displayName).font(DesignTokens.Typography.popoverItem).lineLimit(1).truncationMode(.tail)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PopupItemButtonStyle())
                            .contextMenu {
                                Button("Open") { onOpen(app) }
                                if let onRemoveApp { Button("Remove from Folder", role: .destructive) { onRemoveApp(app) } }
                            }
                            .accessibilityLabel(app.displayName)
                        }
                    }
                }
            }
            .frame(width: 284)
        }
    }
}

// MARK: - Stack

/// Loads a stack's files when the pop-up opens and keeps them fresh.
@MainActor
final class StackContentsModel: ObservableObject {
    @Published private(set) var entries: [FileEntry] = []
    @Published private(set) var error: String?
    private var subscription: Subscription?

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

    @StateObject private var model = StackContentsModel()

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
                        content(palette: palette)
                        Divider().overlay(palette.popoverSeparator)
                        Button(action: onOpenFolder) {
                            Text("Open \(stack.name)").font(DesignTokens.Typography.link).foregroundStyle(palette.link)
                        }
                        .buttonStyle(.plain).padding(.horizontal, 6).padding(.bottom, 2)
                    }
                    .frame(width: display == .grid ? 336 : 248)
                }
            }
        }
        .onAppear { model.load(stack, provider: provider) }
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
                    ForEach(model.entries) { file in
                        Button { onOpenFile(file) } label: {
                            VStack(spacing: 4) {
                                AppIconView(image: IconProvider.shared.icon(forFile: file.path, size: 96), size: 48)
                                Text(file.name).font(DesignTokens.Typography.popoverItem).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PopupItemButtonStyle())
                        .contextMenu { fileMenu(file) }
                        .onDrag { NSItemProvider(object: URL(fileURLWithPath: file.path) as NSURL) }
                    }
                }
                .padding(4)
            }
            .frame(maxHeight: 320)
        } else {
            VStack(spacing: 0) {
                ForEach(model.entries.prefix(12)) { file in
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
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PopupItemButtonStyle())
                    .contextMenu { fileMenu(file) }
                    .onDrag { NSItemProvider(object: URL(fileURLWithPath: file.path) as NSURL) }
                    .accessibilityLabel(file.name)
                }
            }
        }
    }

    /// Classic macOS fan: files rise in an arc next to the dock, newest nearest.
    private func fan(palette: MaterialPalette) -> some View {
        let files = Array(model.entries.prefix(10))
        return VStack(alignment: .leading, spacing: 4) {
            Button(action: onOpenFolder) {
                Label("Open in Finder", systemImage: "arrow.up.forward.app")
                    .font(DesignTokens.Typography.link)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(palette.popoverBackground))
            }
            .buttonStyle(.plain)
            ForEach(Array(files.enumerated().reversed()), id: \.element.id) { index, file in
                let t = Double(index) / Double(max(1, files.count - 1))
                Button { onOpenFile(file) } label: {
                    HStack(spacing: 8) {
                        AppIconView(image: IconProvider.shared.icon(forFile: file.path, size: 96), size: 46)
                        Text(file.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)
                .offset(x: CGFloat(t * t) * 60)
                .rotationEffect(.degrees(-t * 8), anchor: .bottomLeading)
                .contextMenu { fileMenu(file) }
            }
        }
        .padding(8)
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
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(isPressed ? 0.14 : (hovering ? 0.07 : 0))))
            .onHover { hovering = $0 }
    }
}
