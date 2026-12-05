import AppKit
import Combine
import HarborCore
import HarborUI
import HarborExtensionHost

/// The menu bar item: quick access to editing, Spaces, presets, Settings and Quit.
/// Quit always restores the system Dock, so this menu is also the escape hatch.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let store: DockStore
    private let windows: DockWindowManager
    private let auxiliary: AuxiliaryWindows
    private var cancellables = Set<AnyCancellable>()
    /// For the Safe Mode item (set after init).
    weak var registry: ExtensionRegistry?

    init(store: DockStore, windows: DockWindowManager, auxiliary: AuxiliaryWindows) {
        self.store = store
        self.windows = windows
        self.auxiliary = auxiliary
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "Harbor")
            button.image?.isTemplate = true
            button.toolTip = "Harbor"
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        // "Show Harbor in the menu bar" (Settings → Behaviour, or the dock's menu).
        statusItem.isVisible = store.behaviour.showMenuBarIcon
        store.$settings
            .map(\.behaviour.showMenuBarIcon)
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] shown in self?.statusItem.isVisible = shown }
            .store(in: &cancellables)

        store.$lastError
            .receive(on: RunLoop.main)
            .sink { [weak self] error in
                self?.statusItem.button?.image = NSImage(systemSymbolName: error == nil ? "dock.rectangle" : "exclamationmark.triangle",
                                                         accessibilityDescription: "Harbor")
                self?.statusItem.button?.toolTip = error ?? "Harbor"
            }
            .store(in: &cancellables)
    }

    // Rebuild every time so Spaces and states are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        addSafeModeItems(to: menu)

        if let error = store.lastError {
            let item = NSMenuItem(title: error, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(item)
            menu.addItem(action("Dismiss", #selector(dismissError)))
            menu.addItem(.separator())
        }

        menu.addItem(action(store.isEditing ? "Done Editing" : "Edit Dock", #selector(toggleEdit), key: "e"))
        menu.addItem(action("Add Widget…", #selector(addWidget)))

        let spaces = NSMenuItem(title: "Dock Spaces", action: nil, keyEquivalent: "")
        let spacesMenu = NSMenu()
        for (i, space) in store.settings.spaces.enumerated() {
            let item = action(space.name, #selector(switchSpace(_:)), key: i < 9 ? "\(i + 1)" : "")
            item.keyEquivalentModifierMask = [.command, .option]
            item.representedObject = space.id
            item.state = space.id == store.activeSpace.id ? .on : .off
            item.image = NSImage(systemSymbolName: space.symbolName, accessibilityDescription: nil)
            spacesMenu.addItem(item)
        }
        spacesMenu.addItem(.separator())
        spacesMenu.addItem(action("New Space from Current Dock", #selector(newSpace)))
        spaces.submenu = spacesMenu
        menu.addItem(spaces)

        let presets = NSMenuItem(title: "Presets", action: nil, keyEquivalent: "")
        let presetsMenu = NSMenu()
        for preset in PresetCatalog.all {
            let item = action(preset.name, #selector(applyPreset(_:)))
            item.representedObject = preset.id
            item.toolTip = preset.summary
            item.image = NSImage(systemSymbolName: preset.symbolName, accessibilityDescription: nil)
            presetsMenu.addItem(item)
        }
        presets.submenu = presetsMenu
        menu.addItem(presets)

        menu.addItem(.separator())
        menu.addItem(action(windows.hidden ? "Show Harbor" : "Hide Harbor", #selector(toggleHidden), key: "h"))
        menu.addItem(action("Settings…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(action("Quit Harbor and Restore Dock", #selector(quit), key: "q"))
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func toggleEdit() {
        // Editing a dock hidden with ⌥⌘D / "Hide Harbor" would show nothing.
        if windows.hidden && !store.isEditing { windows.setHidden(false) }
        store.isEditing.toggle()
    }
    @objc private func addWidget() { auxiliary.showGallery() }
    @objc private func openSettings() { auxiliary.showSettings() }
    @objc private func dismissError() { store.clearError() }
    @objc private func toggleHidden() { windows.setHidden(!windows.hidden) }
    @objc private func newSpace() { store.addSpace(named: "Space \(store.settings.spaces.count + 1)") }
    @objc private func quit() { NSApp.terminate(nil) }

    /// "Safe Mode — extensions paused" + Restart Normally, while in Safe Mode.
    private func addSafeModeItems(to menu: NSMenu) {
        guard registry?.safeModeReason != nil else { return }
        let banner = NSMenuItem(title: SafeModePolicy.bannerTitle, action: nil, keyEquivalent: "")
        banner.image = NSImage(systemSymbolName: "shield.lefthalf.filled", accessibilityDescription: nil)
        menu.addItem(banner)
        menu.addItem(action(SafeModePolicy.restartTitle, #selector(restartNormally)))
        menu.addItem(.separator())
    }

    @objc private func restartNormally() {
        guard let registry else { return }
        Task { await registry.exitSafeMode() }
    }

    @objc private func switchSpace(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { store.switchToSpace(id) }
    }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let preset = PresetCatalog.preset(id: id) else { return }
        store.applyPreset(preset)
    }
}
