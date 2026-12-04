import AppKit
import Combine
import SwiftUI
import HarborCore
import HarborUI
import HarborExtensionHost

/// Shows `ExtensionRegistry.diagnostics.toast` as a small glass HUD just
/// inside the dock's edge on the main display: "Reloaded X in 0.9 s" after a
/// developer-mode reload, or a failure. Click-through, never takes focus.
@MainActor
final class ExtensionToastController {
    private let store: DockStore
    private let registry: ExtensionRegistry
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?
    private var cancellable: AnyCancellable?

    init(store: DockStore, registry: ExtensionRegistry) {
        self.store = store
        self.registry = registry
        cancellable = registry.diagnostics.$toast
            .receive(on: RunLoop.main)
            .sink { [weak self] toast in
                guard let self else { return }
                if let toast { self.show(toast) } else { self.hide() }
            }
    }

    private func show(_ toast: ExtensionToast) {
        let size = ExtensionToastView.size(for: toast)
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: ExtensionToastView(toast: toast))
        panel.setFrame(frame(for: size), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideWork?.cancel()
        let id = toast.id
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.registry.diagnostics.dismissToast(id) }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + toast.displayDuration, execute: work)
    }

    private func hide() {
        hideWork?.cancel()
        hideWork = nil
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary]
        return p
    }

    /// Centred along the dock on the main display, just beyond its inner edge.
    private func frame(for size: CGSize) -> NSRect {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenFrame = HarborRect(screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900))
        let appearance = store.appearance(forDisplay: nil)
        let space = store.space(forDisplay: nil)
        let metrics = DockGeometry.Metrics(appearance: appearance, rowMode: space.layout.rowMode)
        let rows = store.rows(forDisplay: nil).map { $0.map(\.item.content) }
        let depth = store.behaviour.position.isVertical ? metrics.iconSize + 2 * metrics.padding : metrics.bodyDepth(rows)
        let rect = ExtensionToast.frame(screen: screenFrame, position: store.behaviour.position, dockDepth: depth,
                                        edgeOffset: store.behaviour.edgeOffset, size: (Double(size.width), Double(size.height)))
        return rect.cgRect
    }
}
