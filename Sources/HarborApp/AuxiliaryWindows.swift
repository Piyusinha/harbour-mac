import AppKit
import SwiftUI
import HarborCore
import HarborUI
import HarborExtensionHost

/// Regular titled windows: Settings, onboarding and the widget gallery.
/// Opening one temporarily makes Harbor a regular app so the window can take
/// focus, then returns to agent mode when the last one closes.
@MainActor
final class AuxiliaryWindows: NSObject, NSWindowDelegate {
    private let store: DockStore
    private let registry: ExtensionRegistry
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var galleryWindow: NSWindow?

    init(store: DockStore, registry: ExtensionRegistry) {
        self.store = store
        self.registry = registry
    }

    func showSettings() {
        if settingsWindow == nil {
            let w = makeWindow(title: "Harbor Settings", size: NSSize(width: 780, height: 560),
                               content: SettingsRootView(store: store, registry: registry))
            w.setFrameAutosaveName("HarborSettings")
            w.styleMask.insert(.resizable)
            w.minSize = NSSize(width: 680, height: 460)
            settingsWindow = w
        }
        present(settingsWindow)
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let view = OnboardingView(store: store) { [weak self] in
                guard let self else { return }
                self.store.completeOnboarding()
                // At launch the system Dock is only hidden after onboarding, and
                // `updateBehaviour` only acts on changes, so apply the choice now.
                if self.store.behaviour.hideSystemDock, !self.store.services.systemDock.isSystemDockHidden {
                    do {
                        try self.store.services.systemDock.setSystemDockHidden(true)
                        try self.store.services.systemDock.alignHiddenDock(to: self.store.behaviour.position)
                    }
                    catch { self.store.reportError("Couldn't hide the system Dock: \(error.localizedDescription)") }
                }
                self.onboardingWindow?.close()
            }
            let w = makeWindow(title: "Welcome to Harbor", size: NSSize(width: 720, height: 560), content: view)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            onboardingWindow = w
        }
        present(onboardingWindow)
    }

    func showGallery() {
        if galleryWindow == nil {
            let binding = Binding<Bool>(get: { [weak self] in self?.galleryWindow?.isVisible ?? false },
                                        set: { [weak self] shown in if !shown { self?.galleryWindow?.close() } })
            let w = makeWindow(title: "Add Widgets", size: NSSize(width: 760, height: 560),
                               content: WidgetGallerySheet(store: store, registry: registry, isPresented: binding))
            galleryWindow = w
        }
        present(galleryWindow)
    }

    private func makeWindow<V: View>(title: String, size: NSSize, content: V) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.contentViewController = NSHostingController(rootView: content)
        w.setContentSize(size)
        w.center()
        w.delegate = self
        return w
    }

    private func present(_ window: NSWindow?) {
        guard let window else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // An agent (LSUIElement) app that has just switched to `.regular`, notably
        // at launch for onboarding, can lose this first activation and leave the
        // window behind the frontmost app. Repeat once the policy change has applied.
        DispatchQueue.main.async {
            guard window.isVisible, !window.isKeyWindow else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        if closing === galleryWindow { galleryWindow = nil }
        if closing === onboardingWindow { onboardingWindow = nil }
        // Return to an agent app (no Dock icon / menu bar) once nothing is open.
        Task { @MainActor [weak self] in
            guard let self else { return }
            let anyVisible = [self.settingsWindow, self.onboardingWindow, self.galleryWindow].contains { $0?.isVisible == true }
            if !anyVisible { NSApp.setActivationPolicy(.accessory) }
        }
    }
}
