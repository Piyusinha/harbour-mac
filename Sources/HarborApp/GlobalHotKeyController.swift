import AppKit
import Combine
import HarborCore
import HarborUI

/// Registers Harbor's global shortcuts (⌥⌘D show/hide, ⌥⇧⌘D edit mode, ⌃F3
/// keyboard focus) while
/// Settings → Behaviour → "Keyboard shortcuts" is on, and re-registers when it
/// changes. Registration problems (a combination another app owns) are shown
/// next to the setting through `DockStore.hotKeyProblems`.
@MainActor
final class GlobalHotKeyController {
    private let service: GlobalHotKeyRegistering
    private let store: DockStore
    private let windows: DockWindowManager
    private var registrations: [HarborSubscription] = []
    private var cancellable: AnyCancellable?

    init(service: GlobalHotKeyRegistering, store: DockStore, windows: DockWindowManager) {
        self.service = service
        self.store = store
        self.windows = windows
    }

    func start() {
        cancellable = store.$settings
            .map(\.behaviour.globalHotKeys)
            .removeDuplicates()
            .sink { [weak self] _ in
                // `$settings` publishes before the property changes; read it on the next pass.
                DispatchQueue.main.async { self?.apply() }
            }
    }

    func stop() {
        cancellable = nil
        registrations.forEach { $0.cancel() }
        registrations.removeAll()
    }

    private func apply() {
        registrations.forEach { $0.cancel() }
        registrations.removeAll()
        var problems: [HarborHotKeyAction: String] = [:]
        for (action, combo) in HarborHotKeyAction.registrations(for: store.behaviour) {
            do {
                registrations.append(try service.register(combo) { [weak self] in
                    MainActor.assumeIsolated { self?.perform(action) }
                })
            } catch {
                problems[action] = error.localizedDescription
            }
        }
        store.setHotKeyProblems(problems)
    }

    private func perform(_ action: HarborHotKeyAction) {
        switch action {
        case .toggleDock:
            windows.setHidden(!windows.hidden)
        case .toggleEditMode:
            if windows.hidden { windows.setHidden(false) }
            store.isEditing.toggle()
        case .focusDock:
            windows.focusDock()
        }
    }
}
