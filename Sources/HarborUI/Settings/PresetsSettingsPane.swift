import SwiftUI
import HarborCore

/// Presets: ready-made docks applied in one click, plus sharing as files.
struct PresetsSettingsPane: View {
    @ObservedObject var store: DockStore
    @State private var confirming: Preset?

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 14)]

    var body: some View {
        Form {
            Section {
                SettingsPaneHeader(pane: .presets, subtitle: "Start from a ready-made dock. Apply replaces the current Space; Apply as New Space keeps it.")
            }
            Section("Presets") {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(Array(PresetCatalog.all.enumerated()), id: \.element.id) { index, preset in
                        PresetCard(preset: preset, previewLayout: store.previewLayout(for: preset), wallpaper: index,
                                   isCurrent: store.activeSpace.presetID == preset.id,
                                   onApply: { confirming = preset },
                                   onApplyAsNew: { store.applyPreset(preset, asNewSpace: true) },
                                   onExport: { PresetFilePanels.export(preset: preset, store: store) })
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                HStack {
                    Button("Import Preset File…") { PresetFilePanels.importPreset(into: store) }
                    Button("Export Current Space…") { PresetFilePanels.export(space: store.activeSpace, store: store) }
                }
            } header: {
                Text("Sharing")
            } footer: {
                Text("Preset files (.harborpreset) contain the layout and look, never personal data. Imported presets become a new Space.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Presets")
        .confirmationDialog("Apply \u{201C}\(confirming?.name ?? "")\u{201D}?", isPresented: confirmBinding, titleVisibility: .visible) {
            Button("Replace Current Space") {
                if let p = confirming { store.applyPreset(p) }
                confirming = nil
            }
            Button("Apply as New Space") {
                if let p = confirming { store.applyPreset(p, asNewSpace: true) }
                confirming = nil
            }
            Button("Cancel", role: .cancel) { confirming = nil }
        } message: {
            Text(store.appRules.smartApps
                 ? "Replacing changes the look and widgets of \u{201C}\(store.activeSpace.name)\u{201D}. Your apps stay the same in every preset."
                 : "Replacing changes the apps and widgets of \u{201C}\(store.activeSpace.name)\u{201D}. You can undo it in edit mode.")
        }
    }

    private var confirmBinding: Binding<Bool> {
        Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } })
    }
}

/// A preset card: miniature preview on a wallpaper, name, summary and actions.
struct PresetCard: View {
    var preset: Preset
    /// The preset's look and widgets with the apps the dock shows now.
    var previewLayout: DockLayout
    var wallpaper: Int
    var isCurrent: Bool
    var onApply: () -> Void
    var onApplyAsNew: () -> Void
    var onExport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                WallpaperGradient(style: wallpaper)
                MiniDockPreview(appearance: preset.appearance, layout: previewLayout, scale: 0.22)
                    .padding(8)
            }
            .frame(height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isCurrent ? Color.accentColor : .clear, lineWidth: 2))

            HStack(spacing: 6) {
                Image(systemName: preset.symbolName).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(preset.name).font(.headline).accessibilityAddTraits(.isHeader)
                if isCurrent { Text("Current").font(.caption).foregroundStyle(.secondary) }
            }
            Text(preset.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            HStack {
                Button("Apply", action: onApply)
                    .accessibilityLabel("Apply \(preset.name)")
                Menu {
                    Button("Apply as New Space", action: onApplyAsNew)
                    Button("Export as File…", action: onExport)
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("More actions for \(preset.name)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(preset.name) preset")
    }
}
