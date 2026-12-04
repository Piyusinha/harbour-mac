import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HarborCore

/// Open/save panels for `.harborpreset` files and whole-settings backups.
@MainActor
enum PresetFilePanels {
    private static var presetTypes: [UTType] {
        [UTType(filenameExtension: PresetDocument.fileExtension) ?? .json, .json]
    }

    /// Exports a Space (with the look it shows with) as a preset file.
    static func export(space: DockSpace, store: DockStore) {
        let doc = PresetDocument(space: space, appearance: store.settings.appearance(for: space), generator: AppVersion.harborVersion)
        save(doc, store: store)
    }

    /// Exports a built-in preset (handy as a starting point for sharing).
    static func export(preset: Preset, store: DockStore) {
        save(PresetDocument(preset: preset, generator: AppVersion.harborVersion), store: store)
    }

    private static func save(_ doc: PresetDocument, store: DockStore) {
        let panel = NSSavePanel()
        panel.title = "Export Preset"
        panel.nameFieldStringValue = PresetDocumentCodec.suggestedFileName(for: doc)
        panel.allowedContentTypes = presetTypes
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try PresetDocumentCodec.encode(doc).write(to: url, options: .atomic)
        } catch {
            presentError("Couldn't export the preset: \(error.localizedDescription)")
        }
    }

    /// Imports a preset file as a new Space and switches to it.
    static func importPreset(into store: DockStore) {
        let panel = NSOpenPanel()
        panel.title = "Import Preset"
        panel.allowedContentTypes = presetTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let doc = try PresetDocumentCodec.decode(try Data(contentsOf: url))
            var space = PresetDocumentCodec.makeSpace(from: doc)
            space.name = SpaceHelpers.uniqueName(space.name, existing: store.settings.spaces.map(\.name))
            var settings = store.settings
            settings.spaces.append(space)
            settings.activeSpaceID = space.id
            store.replaceSettings(settings)
        } catch let e as PresetDocumentError {
            presentError(e.description)
        } catch {
            presentError("Couldn't import the preset: \(error.localizedDescription)")
        }
    }

    /// "Export Settings…": a full backup of every Space, look and extension state.
    static func exportSettings(from store: DockStore) {
        let panel = NSSavePanel()
        panel.title = "Export Harbor Settings"
        panel.nameFieldStringValue = "Harbor Settings.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try SettingsArchive.encode(store.settings).write(to: url, options: .atomic) }
        catch { presentError("Couldn't export settings: \(error.localizedDescription)") }
    }

    /// "Import Settings…": replaces everything after confirmation by the caller.
    static func importSettings(into store: DockStore) {
        let panel = NSOpenPanel()
        panel.title = "Import Harbor Settings"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { store.replaceSettings(try SettingsArchive.decode(try Data(contentsOf: url))) }
        catch { presentError("That file isn't a Harbor settings backup (\(error.localizedDescription)).") }
    }

    private static func presentError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Harbor"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
