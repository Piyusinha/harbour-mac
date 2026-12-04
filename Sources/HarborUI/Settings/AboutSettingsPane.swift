import SwiftUI
import AppKit
import HarborCore
import HarborExtensionHost

/// About: version, backup/restore and a guarded reset.
struct AboutSettingsPane: View {
    @ObservedObject var store: DockStore
    @ObservedObject var registry: ExtensionRegistry
    @State private var confirmReset = false
    @State private var confirmImport = false

    var body: some View {
        Form {
            Section {
                SettingsPaneHeader(pane: .about, subtitle: "A custom dock for macOS, built to be shaped and extended.")
                LabeledContent("Version", value: AppVersion.short)
                LabeledContent("Build", value: AppVersion.build)
                LabeledContent("Spaces", value: "\(store.settings.spaces.count)")
                LabeledContent("Settings file") {
                    Button("Show in Finder") {
                        let url = JSONFileSettingsStore.defaultDirectory().appendingPathComponent("settings.json")
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            }
            Section {
                HStack {
                    Button("Export Settings…") { PresetFilePanels.exportSettings(from: store) }
                    Button("Import Settings…") { confirmImport = true }
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("A backup includes every Space, look and extension setting. Importing replaces your current settings.")
            }
            Section {
                // Goes through the registry so folder watching starts/stops too; the
                // registry reports the change back to the store for persistence.
                Toggle("Developer mode", isOn: Binding(get: { store.settings.developerMode },
                                                       set: { on in
                                                           registry.developerMode = on
                                                           if store.settings.developerMode != on { store.setDeveloperMode(on) }
                                                       }))
                Button("Reset Harbor…", role: .destructive) { confirmReset = true }
            } header: {
                Text("Maintenance")
            } footer: {
                Text("Reset returns every setting to the Everyday preset. Extensions stay installed.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("About")
        .confirmationDialog("Reset Harbor?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Everything", role: .destructive) {
                var fresh = HarborSettings.makeDefault()
                fresh.hasCompletedOnboarding = store.settings.hasCompletedOnboarding
                fresh.extensions = store.settings.extensions
                store.replaceSettings(fresh)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All Spaces and looks will be replaced. Consider exporting your settings first.")
        }
        .confirmationDialog("Import settings?", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("Choose File…") { PresetFilePanels.importSettings(into: store) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces all your current Spaces and settings.")
        }
    }
}
