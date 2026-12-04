import SwiftUI
import HarborCore
import HarborSDK
import HarborDesign
import HarborExtensionHost

/// The floating glass bar shown above the dock while editing
/// ("Editing dock · Home space", Add, rows, Undo/Redo, Presets, Spaces, Done).
public struct EditModeToolbar: View {
    @ObservedObject var store: DockStore
    @ObservedObject var registry: ExtensionRegistry
    @State private var showingGallery = false
    /// Opens the gallery in its own window. A sheet on the borderless,
    /// non-activating dock panel can't take keyboard focus and is placed against
    /// the panel's top edge, so the dock passes the host's gallery here.
    private let onAddWidget: (() -> Void)?

    public init(store: DockStore, registry: ExtensionRegistry, onAddWidget: (() -> Void)? = nil) {
        self.store = store
        self.registry = registry
        self.onAddWidget = onAddWidget
    }

    public var body: some View {
        HStack(spacing: 8) {
            Text(EditModeCopy.title(spaceName: store.activeSpace.name))
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .padding(.leading, 8)
                .accessibilityAddTraits(.isHeader)

            Divider().frame(height: 18)

            Button { if let onAddWidget { onAddWidget() } else { showingGallery = true } } label: {
                Label("Add Widget", systemImage: "plus.square.on.square")
            }
            .keyboardShortcut("n", modifiers: [.command])
            .help("Browse widgets to add")

            Menu {
                Button("App…") { EditModeActions.addApps(to: store) }
                Button("Folder") { EditModeActions.addFolder(to: store) }
                Button("Stack…") { EditModeActions.addStack(to: store) }
                Button("Divider") { EditModeActions.addDivider(to: store) }
                let itemSources = registry.records.filter { $0.status.isRunnable && !$0.manifest.dockItems.isEmpty }
                if !itemSources.isEmpty {
                    Divider()
                    ForEach(itemSources) { record in
                        ForEach(record.manifest.dockItems, id: \.kind) { contribution in
                            Button(contribution.name) {
                                store.add(DockItem(content: .extensionItem(ExtensionItemReference(
                                    extensionID: record.manifest.id, kind: contribution.kind, name: contribution.name))))
                            }
                        }
                    }
                }
            } label: {
                Label("Add", systemImage: "plus")
            }
            .fixedSize()
            .accessibilityLabel("Add an app, folder, stack or divider")

            Picker("Dock rows", selection: store.bindRowMode) {
                Image(systemName: "rectangle").accessibilityLabel("One row").tag(RowMode.one)
                Image(systemName: "rectangle.split.1x2").accessibilityLabel("Two rows").tag(RowMode.two)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("One row or two rows")

            ControlGroup {
                Button { store.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!store.canUndo)
                    .keyboardShortcut("z", modifiers: [.command])
                    .accessibilityLabel("Undo")
                    .help("Undo (⌘Z)")
                Button { store.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!store.canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .accessibilityLabel("Redo")
                    .help("Redo (⇧⌘Z)")
            }
            .fixedSize()

            Menu {
                if let id = store.activeSpace.presetID, let preset = PresetCatalog.preset(id: id) {
                    Button("Reset to \u{201C}\(preset.name)\u{201D}") { EditModeActions.resetToPreset(store) }
                    Divider()
                }
                ForEach(PresetCatalog.all) { preset in
                    Button { store.applyPreset(preset) } label: { Label(preset.name, systemImage: preset.symbolName) }
                }
            } label: {
                Label("Presets", systemImage: "sparkles.rectangle.stack")
            }
            .fixedSize()

            Menu {
                ForEach(store.settings.spaces) { space in
                    Button {
                        store.switchToSpace(space.id)
                    } label: {
                        if space.id == store.settings.activeSpaceID {
                            Label(space.name, systemImage: "checkmark")
                        } else {
                            Label(space.name, systemImage: space.symbolName)
                        }
                    }
                }
                Divider()
                Button("New Space from Current Dock") {
                    store.addSpace(named: SpaceHelpers.uniqueName(store.activeSpace.name, existing: store.settings.spaces.map(\.name)))
                }
            } label: {
                Label("Spaces", systemImage: "square.stack.3d.up")
            }
            .fixedSize()

            if hasPreset {
                Button("Reset to Preset") { EditModeActions.resetToPreset(store) }
                    .help("Put this Space back to its preset layout")
            }

            Button("Done") { store.isEditing = false }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .help("Finish editing (Return or Escape)")
        }
        .labelStyle(.titleAndIcon)
        .controlSize(.regular)
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(GlassBackground(material: toolbarMaterial, tint: store.appearance.tint, cornerRadius: 22))
        .environment(\.colorScheme, toolbarMaterial == .dark ? .dark : .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dock editing tools")
        .onExitCommand { store.isEditing = false }
        .sheet(isPresented: $showingGallery) {
            WidgetGallerySheet(store: store, registry: registry, isPresented: $showingGallery)
        }
    }

    /// True when the active Space came from a known preset (shows "Reset to Preset").
    private var hasPreset: Bool {
        guard let id = store.activeSpace.presetID else { return false }
        return PresetCatalog.preset(id: id) != nil
    }

    /// Light glass, except dark when the dock itself is dark (keeps contrast).
    private var toolbarMaterial: DockMaterial { store.effectiveAppearance.material == .dark ? .dark : .light }
}
