import SwiftUI
import AppKit
import HarborCore
import HarborPlatform

/// Spaces: saved dock layouts you can switch between, each optionally with its own look.
struct SpacesSettingsPane: View {
    @ObservedObject var store: DockStore
    @State private var renaming: DockSpace?
    @State private var pendingDelete: DockSpace?

    var body: some View {
        Form {
            Section {
                SettingsPaneHeader(pane: .spaces, subtitle: "Save different docks for work, music or focus and switch in one click.")
            }

            Section {
                ForEach(Array(store.settings.spaces.enumerated()), id: \.element.id) { index, space in
                    SpaceRow(space: space, isActive: space.id == store.settings.activeSpaceID)
                        .contentShape(Rectangle())
                        .onTapGesture { store.switchToSpace(space.id) }
                        .contextMenu { menu(for: space, index: index) }
                        .accessibilityAction(named: "Switch to this Space") { store.switchToSpace(space.id) }
                }
                .onMove { store.moveSpaces(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("Dock Spaces")
            } footer: {
                Text("Click a Space to switch to it. Right-click for more options.")
            }

            Section {
                HStack {
                    Button("New Space from Current Dock") {
                        let name = SpaceHelpers.uniqueName(store.activeSpace.name, existing: store.settings.spaces.map(\.name))
                        store.addSpace(named: name)
                    }
                    Menu("New Space from Preset") {
                        ForEach(PresetCatalog.all) { preset in
                            Button {
                                store.applyPreset(preset, asNewSpace: true)
                            } label: { Label(preset.name, systemImage: preset.symbolName) }
                        }
                    }
                    .fixedSize()
                }
            }

            Section {
                Picker("Docks on multiple displays", selection: store.bindBehaviour(\.multiDisplay)) {
                    ForEach(MultiDisplayMode.allCases, id: \.self) { mode in
                        Text(DisplayAssignmentResolver.label(for: mode).title).tag(mode)
                    }
                }
                if store.behaviour.multiDisplay == .perDisplay {
                    DisplayAssignmentList(store: store)
                }
            } header: {
                Text("Switching")
            } footer: {
                Text("With a separate dock on each display, every screen can show its own Space.")
            }

            Section {
                Toggle(isOn: ownAppearanceBinding) {
                    Text("\u{201C}\(store.activeSpace.name)\u{201D} has its own look")
                    Text("When on, Appearance changes apply only to this Space.")
                }
            } header: {
                Text("Current Space")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Spaces")
        .sheet(item: $renaming) { space in
            SpaceRenameSheet(space: space) { name, symbol in
                store.renameSpace(space.id, to: name, symbolName: symbol)
            }
        }
        .confirmationDialog("Delete \u{201C}\(pendingDelete?.name ?? "")\u{201D}?", isPresented: deleteBinding, titleVisibility: .visible) {
            Button("Delete Space", role: .destructive) {
                if let s = pendingDelete { store.deleteSpace(s.id) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("Its layout will be removed. Apps and extensions are not affected.")
        }
    }

    @ViewBuilder
    private func menu(for space: DockSpace, index: Int) -> some View {
        Button("Switch to Space") { store.switchToSpace(space.id) }
        Button("Rename…") { renaming = space }
        Button("Duplicate") { store.duplicateSpace(space.id) }
        Divider()
        Button("Move Up") { store.moveSpaces(fromOffsets: IndexSet(integer: index), toOffset: index - 1) }
            .disabled(index == 0)
        Button("Move Down") { store.moveSpaces(fromOffsets: IndexSet(integer: index), toOffset: index + 2) }
            .disabled(index >= store.settings.spaces.count - 1)
        Divider()
        Button("Export as Preset…") { PresetFilePanels.export(space: space, store: store) }
        Button("Delete…", role: .destructive) { pendingDelete = space }
            .disabled(store.settings.spaces.count <= 1)
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private var ownAppearanceBinding: Binding<Bool> {
        Binding(get: { store.activeSpace.appearanceOverride != nil },
                set: { store.setSpaceUsesOwnAppearance($0) })
    }
}

/// One Space in the list: icon strip, name, summary, active checkmark.
struct SpaceRow: View {
    var space: DockSpace
    var isActive: Bool

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 3) {
                ForEach(SpaceHelpers.previewApps(of: space), id: \.key) { app in
                    Image(nsImage: IconProvider.shared.icon(for: app, size: 36))
                        .resizable()
                        .frame(width: 18, height: 18)
                }
            }
            .padding(.horizontal, 5).padding(.vertical, 4)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)

            Image(systemName: space.symbolName).foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(space.name).fontWeight(.medium)
                Text(SpaceHelpers.summary(of: space)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isActive {
                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isActive ? "Active" : "")
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }
}

/// Rename a Space and pick its SF Symbol.
struct SpaceRenameSheet: View {
    var space: DockSpace
    var onSave: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var symbol: String

    init(space: DockSpace, onSave: @escaping (String, String) -> Void) {
        self.space = space
        self.onSave = onSave
        _name = State(initialValue: space.name)
        _symbol = State(initialValue: space.symbolName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Rename Space").font(.headline).accessibilityAddTraits(.isHeader)
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            Text("Symbol").font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 8), spacing: 6) {
                ForEach(SpaceHelpers.symbolChoices, id: \.self) { s in
                    Button { symbol = s } label: {
                        Image(systemName: s)
                            .frame(width: 32, height: 32)
                            .background(symbol == s ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(s.replacingOccurrences(of: ".", with: " "))
                    .accessibilityAddTraits(symbol == s ? [.isSelected] : [])
                }
            }
            HStack {
                Button("Suggest") { symbol = SpaceHelpers.suggestedSymbol(for: name) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        onSave(trimmed, symbol)
        dismiss()
    }
}
