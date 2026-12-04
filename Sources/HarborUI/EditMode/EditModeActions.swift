import Foundation
import AppKit
import UniformTypeIdentifiers
import HarborCore

/// Edit-mode actions that need AppKit panels. Kept apart from the views so the
/// toolbar, context menus and keyboard shortcuts can share them.
@MainActor
enum EditModeActions {
    /// Lets the user pick one or more apps and pins them.
    static func addApps(to store: DockStore) {
        let panel = NSOpenPanel()
        panel.title = "Add Apps to Dock"
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            store.add(DockItem(content: .app(appReference(for: url))))
        }
    }

    static func appReference(for url: URL) -> AppReference {
        let bundle = Bundle(url: url)
        let name = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "", options: [.anchored, .backwards])
        return AppReference(bundleIdentifier: bundle?.bundleIdentifier, path: bundle?.bundleIdentifier == nil ? url.path : nil, displayName: name)
    }

    /// Adds an empty app folder; apps are dragged into it in edit mode.
    static func addFolder(to store: DockStore) {
        let existing = store.activeSpace.layout.apps.compactMap { item -> String? in
            if case .folder(let f) = item.content { return f.name }; return nil
        }
        let name = SpaceHelpers.uniqueName("Folder", existing: existing)
        store.add(DockItem(content: .folder(AppFolder(name: name, apps: [], symbolName: "folder"))))
    }

    /// Lets the user pick a folder and adds it as a stack.
    static func addStack(to store: DockStore) {
        let panel = NSOpenPanel()
        panel.title = "Add a Stack"
        panel.prompt = "Add Stack"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = (url.path as NSString).abbreviatingWithTildeInPath
        store.add(DockItem(content: .stack(FileStack(name: url.lastPathComponent, path: path))))
    }

    /// Adds a divider at the end of the apps shelf (just before Trash). The
    /// default insertion point sits next to the existing divider, where the
    /// editor would collapse the duplicate and nothing would appear to happen.
    static func addDivider(to store: DockStore) {
        let apps = store.activeSpace.layout.apps
        let index = apps.last?.content.isTrash == true ? apps.count - 1 : apps.count
        store.add(.divider, at: max(0, index))
    }

    /// Restores the active Space to the preset it was created from, if any.
    static func resetToPreset(_ store: DockStore) {
        guard let id = store.activeSpace.presetID, let preset = PresetCatalog.preset(id: id) else { return }
        store.applyPreset(preset)
    }
}
