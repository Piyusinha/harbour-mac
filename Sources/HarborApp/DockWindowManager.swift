import AppKit
import Combine
import HarborCore
import HarborUI
import HarborExtensionHost

/// Keeps one `DockWindowController` per display that should show a dock,
/// according to the multi-display mode (main only, mirrored, per display,
/// follow the pointer), and rebuilds them when displays change.
@MainActor
final class DockWindowManager {
    private let store: DockStore
    private let registry: ExtensionRegistry
    private var controllers: [String: DockWindowController] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var pointerMonitor: Any?
    private var isHidden = false

    var onOpenSettings: (() -> Void)?
    var onPresentGallery: (() -> Void)?

    init(store: DockStore, registry: ExtensionRegistry) {
        self.store = store
        self.registry = registry
    }

    func start() {
        store.$displays
            .combineLatest(store.$settings.map(\.behaviour.multiDisplay).removeDuplicates(),
                           store.$settings.map(\.behaviour.position).removeDuplicates())
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reconcile() }
            .store(in: &cancellables)
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.store.behaviour.multiDisplay == .followPointer else { return }
                self.reconcile()
            }
        }
        reconcile()
    }

    func stop() {
        controllers.values.forEach { $0.close() }
        controllers.removeAll()
        if let m = pointerMonitor { NSEvent.removeMonitor(m) }
        pointerMonitor = nil
        cancellables.removeAll()
    }

    /// Shows or hides every dock (menu bar "Hide Harbor").
    func setHidden(_ hidden: Bool) {
        isHidden = hidden
        controllers.values.forEach { hidden ? $0.panel.orderOut(nil) : $0.show() }
    }

    var hidden: Bool { isHidden }

    private func currentDisplays() -> [DisplayInfo] {
        store.displays.isEmpty ? Self.fallbackDisplays() : store.displays
    }

    private func reconcile() {
        let mode = store.behaviour.multiDisplay
        let p = NSEvent.mouseLocation
        let wanted = DisplayPlacement.displays(for: mode, all: currentDisplays(), pointer: (Double(p.x), Double(p.y)))
        let wantedIDs = Set(wanted.map(\.id))

        for (id, controller) in controllers where !wantedIDs.contains(id) || controller.display != wanted.first(where: { $0.id == id }) {
            controller.close()
            controllers[id] = nil
        }
        for display in wanted where controllers[display.id] == nil {
            let spaceDisplay = mode == .perDisplay ? display.id : nil
            let c = DockWindowController(display: display, spaceDisplayID: spaceDisplay, store: store, registry: registry)
            c.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
            c.onPresentGallery = { [weak self] in self?.onPresentGallery?() }
            controllers[display.id] = c
            if !isHidden { c.show() }
        }
        controllers.values.forEach { $0.layoutPanel() }
    }

    /// Used before the display service has published (first run loop pass).
    static func fallbackDisplays() -> [DisplayInfo] {
        NSScreen.screens.enumerated().map { index, screen in
            let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? UInt32(index)
            let uuid = CGDisplayCreateUUIDFromDisplayID(number).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? "display-\(number)"
            // Qualified: MacTypes' QuickDraw `Rect` is also visible through AppKit.
            return DisplayInfo(id: uuid, name: screen.localizedName, frame: HarborCore.Rect(screen.frame), visibleFrame: HarborCore.Rect(screen.visibleFrame),
                               isMain: index == 0, backingScale: Double(screen.backingScaleFactor))
        }
    }
}
