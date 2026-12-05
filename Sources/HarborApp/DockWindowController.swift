import AppKit
import SwiftUI
import Combine
import HarborCore
import HarborPlatform
import HarborUI
import HarborExtensionHost

/// Owns one dock panel on one display: frame, click-through regions and auto-hide.
///
/// Click-through: the panel spans the whole screen edge (so magnified icons and
/// pop-ups have room), but `ignoresMouseEvents` is only turned off while the
/// pointer is inside a region the SwiftUI view reported (the dock slab,
/// magnification headroom, an open pop-up or the edit toolbar). Everywhere else
/// clicks reach the windows below.
@MainActor
final class DockWindowController: NSObject {
    private(set) var display: DisplayInfo
    private(set) var panel: DockPanel
    private let store: DockStore
    private let registry: ExtensionRegistry
    private let bridge = DockHostBridge()
    let spaceDisplayID: String?
    private var regions: [CGRect] = []       // panel coordinates, top-left origin
    private var pinnedOpen = false
    private var autoHide: AutoHideController
    private var monitors: [Any] = []
    private var timer: Timer?
    /// Interval of `timer` (nil = no timer). See `DockPointerPolling`.
    private var timerInterval: TimeInterval?
    private var userPresent = ActivityMonitor.shared.state.isUserPresent
    private var activity: HarborSubscription?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()
    private var lastWindowCheck = Date.distantPast
    private var cachedFullScreen = false
    private var cachedOverlap = false
    /// A context menu (or the menu bar item's menu) is open: keep the dock up,
    /// like the system Dock, so an auto-hiding dock doesn't slide away under it.
    private var menuTracking = false
    /// A mouse press began on the dock (icon drag, reorder): keep taking events
    /// until it ends, even if the pointer leaves the dock's regions meanwhile.
    private var pressBeganInPanel = false
    private var menuObservers: [NSObjectProtocol] = []
    private var keyObservers: [NSObjectProtocol] = []

    var onOpenSettings: (() -> Void)?
    var onPresentGallery: (() -> Void)?

    /// - Parameter spaceDisplayID: display id used to pick the Dock Space (nil = active space).
    init(display: DisplayInfo, spaceDisplayID: String?, store: DockStore, registry: ExtensionRegistry) {
        self.display = display
        self.spaceDisplayID = spaceDisplayID
        self.store = store
        self.registry = registry
        self.autoHide = AutoHideController(behaviour: store.behaviour)
        self.panel = DockPanel(contentRect: .zero)
        super.init()

        let root = DockRootView(store: store, registry: registry, displayID: spaceDisplayID, screenID: display.id, bridge: bridge)
        let hosting = DockHostingView(rootView: root)
        hosting.sizingOptions = []
        // VoiceOver: the dock is a toolbar-like strip of buttons, like the
        // system Dock's list; the SwiftUI "Dock" container sits inside it.
        hosting.setAccessibilityRole(.toolbar)
        hosting.setAccessibilityLabel("Harbor Dock")
        panel.contentView = hosting

        bridge.onInteractiveRegionsChange = { [weak self] in self?.regions = $0; self?.updatePointer() }
        bridge.onPinnedOpenChange = { [weak self] pinned in self?.pinnedOpen = pinned; self?.evaluateAutoHide() }
        bridge.openSettings = { [weak self] in self?.onOpenSettings?() }
        bridge.presentGallery = { [weak self] in self?.onPresentGallery?() }
        bridge.requestKeyFocus = { [weak self] in self?.panel.makeKey() }
        bridge.endKeyboardFocus = { [weak self] in self?.endKeyboardFocus() }
        panel.onCancel = { [weak self] in self?.bridge.requestCancel() }

        layoutPanel()
        observeStore()
        installMonitors()
        observeMenus()
        observeActivity()
        updatePointer()   // arms the timer / auto-hide state without waiting for a mouse event
    }

    /// Pauses the pointer timer while the user is away, and re-checks full screen
    /// when it can change (Space switch, app activation) instead of polling for it.
    private func observeActivity() {
        SystemActivityObserver.shared.startIfNeeded()
        activity = ActivityMonitor.shared.subscribe { [weak self] _ in
            Task { @MainActor in
                let present = ActivityMonitor.shared.state.isUserPresent   // latest, not captured
                guard let self, self.userPresent != present else { return }
                self.userPresent = present
                self.lastWindowCheck = .distantPast
                self.updatePointer()
            }
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, DockPointerPolling.needsWindowChecks(self.store.behaviour.autoHide) else { return }
                    self.lastWindowCheck = .distantPast
                    self.evaluateAutoHide()
                    // Entering or leaving full screen animates for ~1 s: look again once it settles.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                        guard let self else { return }
                        self.lastWindowCheck = .distantPast
                        self.evaluateAutoHide()
                    }
                }
            })
        }
    }

    // MARK: Keyboard focus

    /// ⌃F3: makes the non-activating panel key (the frontmost app stays active)
    /// and tells the view to focus an item; the dock stays revealed meanwhile.
    func focusFromKeyboard() {
        if keyObservers.isEmpty { observeKeyStatus() }
        show()
        panel.makeKey()
        bridge.focusFromKeyboard()
        evaluateAutoHide()
    }

    /// Escape: hands the keyboard back to the frontmost app's key window.
    private func endKeyboardFocus() {
        NSWorkspace.shared.frontmostApplication?.activate(options: [])
        // An app that was already active may not take key status back; ordering
        // the panel out and in again always drops it (no visible flicker).
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isKeyWindow else { return }
            self.panel.orderOut(nil)
            self.show()
        }
    }

    private func observeKeyStatus() {
        keyObservers.append(NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.bridge.keyboardFocusEnded() }
        })
    }

    private func observeMenus() {
        for (name, tracking) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            menuObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.menuTracking = tracking
                    self?.evaluateAutoHide()
                }
            })
        }
    }

    func show() { panel.orderFrontRegardless() }

    /// Same physical display with new metadata (e.g. `visibleFrame` changed
    /// because the system Dock or menu bar moved): keep the panel and its state.
    func update(display new: DisplayInfo) {
        guard new != display else { return }
        display = new
        layoutPanel()
    }

    func close() {
        timer?.invalidate(); timer = nil; timerInterval = nil
        activity = nil
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        ActivityMonitor.shared.setDock(display.id, revealed: nil)
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        cancellables.removeAll()
        menuObservers.forEach { NotificationCenter.default.removeObserver($0) }
        menuObservers.removeAll()
        keyObservers.forEach { NotificationCenter.default.removeObserver($0) }
        keyObservers.removeAll()
        panel.orderOut(nil)
    }

    // MARK: Frame

    /// Sizes the panel along its screen edge, deep enough for the dock,
    /// magnification and pop-ups.
    func layoutPanel() {
        let behaviour = store.behaviour
        let appearance = store.appearance(forDisplay: spaceDisplayID)
        let space = store.space(forDisplay: spaceDisplayID)
        let metrics = DockGeometry.Metrics(appearance: appearance, rowMode: space.layout.rowMode)
        let rows = store.rows(forDisplay: spaceDisplayID).map { $0.map(\.item.content) }
        var depth = metrics.bodyDepth(rows)
        if behaviour.position.isVertical {
            // Vertical docks are as wide as their widest widget.
            let widest = space.layout.widgets.compactMap { $0.widget.map { metrics.widgetMetrics($0.size).width } }.max() ?? metrics.iconSize
            depth = max(metrics.iconSize, widest) * Double(max(1, rows.count)) + 2 * metrics.padding
        }
        let thickness = DockGeometry.panelThickness(dockDepth: depth, iconSize: metrics.iconSize,
                                                    magnification: appearance.magnification, edgeOffset: behaviour.edgeOffset,
                                                    popupHeadroom: DockGeometry.popupHeadroom(for: behaviour.position))
        let frame = DockGeometry.panelFrame(screen: display.frame, position: behaviour.position, thickness: thickness).cgRect
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // `@Published` fires on every assignment; this runs on every store change
        // (and every pointer move in follow-the-pointer mode), so only set on change.
        if bridge.panelSize != frame.size { bridge.panelSize = frame.size }
        panel.level = behaviour.keepAboveFullScreen ? DockPanel.raisedLevel : DockPanel.dockLevel
        // "Show on all desktops": off keeps the dock on the desktop (Space) it opened on.
        let spaces: NSWindow.CollectionBehavior = behaviour.showInAllSpaces ? .canJoinAllSpaces : []
        // Transient: hidden by macOS during Mission Control (the system Dock shows there).
        let wanted = spaces.union([.transient, .fullScreenAuxiliary, .ignoresCycle])
        if panel.collectionBehavior != wanted { panel.collectionBehavior = wanted }
        autoHide.mode = behaviour.autoHide
        autoHide.revealDelay = behaviour.revealDelay
        autoHide.hideDelay = behaviour.hideDelay
    }

    private func observeStore() {
        store.objectWillChange
            .debounce(for: .milliseconds(30), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.layoutPanel(); self?.evaluateAutoHide() }
            .store(in: &cancellables)
    }

    // MARK: Pointer & auto-hide

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePointer() }
        }) { monitors.append(global) }
        if let presses = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp], handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                if event.type == .leftMouseDown { self.pressBeganInPanel = event.window === self.panel }
                else { self.pressBeganInPanel = false; self.updatePointer() }
            }
            return event
        }) { monitors.append(presses) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            // Local monitors run on the main thread; the handler type isn't main-actor isolated.
            MainActor.assumeIsolated { self?.updatePointer() }
            return event
        }) { monitors.append(local) }
        // A click in another app (global monitors only see those) closes an open
        // folder/stack/preview pop-up, like the system Dock; otherwise the pop-up
        // would stay open and keep the dock pinned visible.
        if let clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.bridge.reportOutsideClick() }
        }) { monitors.append(clicks) }
        // The pointer timer is armed on demand by `rescheduleTimer()`.
    }

    /// Timed transitions (hide/reveal delays), overlap checks, and a pointer re-check
    /// while the panel accepts events (an inactive app then gets neither global nor
    /// local mouse-moved events, so without polling the panel could stay opaque to
    /// clicks after the pointer leaves the dock). Everything else is event-driven:
    /// an idle dock with nothing pending has no timer. It used to tick at 10 Hz per
    /// display forever (600 wake-ups a minute each).
    private func rescheduleTimer() {
        let wanted = DockPointerPolling.interval(pointerInside: !panel.ignoresMouseEvents,
                                                 transitionPending: autoHide.nextDeadline != nil,
                                                 mode: store.behaviour.autoHide, userPresent: userPresent)
        guard wanted != timerInterval else { return }
        timer?.invalidate(); timer = nil
        timerInterval = wanted
        guard let wanted else { return }
        let t = Timer(timeInterval: wanted, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePointer() }
        }
        t.tolerance = PollPolicy.tolerance(for: wanted)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Screen rect of a panel-space region.
    private func screenRect(_ r: CGRect) -> CGRect {
        let f = panel.frame
        return CGRect(x: f.minX + r.minX, y: f.maxY - r.maxY, width: r.width, height: r.height)
    }

    private func pointerInRegions(_ p: NSPoint) -> Bool {
        regions.contains { screenRect($0).insetBy(dx: -2, dy: -2).contains(p) }
    }

    func updatePointer() {
        let p = NSEvent.mouseLocation
        if pressBeganInPanel && NSEvent.pressedMouseButtons & 1 == 0 { pressBeganInPanel = false }
        let inside = pointerInRegions(p) || pressBeganInPanel
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if bridge.pointerInside != inside { bridge.pointerInside = inside }
        evaluateAutoHide()
    }

    private func evaluateAutoHide() {
        let p = NSEvent.mouseLocation
        let zone = DockGeometry.revealZone(screen: display.frame, position: store.behaviour.position, depth: 2).cgRect
        let now = Date()
        let mode = store.behaviour.autoHide
        // Only the modes that care pay for window-server round trips (at most 1/s).
        if !DockPointerPolling.needsWindowChecks(mode) {
            cachedFullScreen = false; cachedOverlap = false
        } else if now.timeIntervalSince(lastWindowCheck) > 1 {
            lastWindowCheck = now
            cachedFullScreen = WindowOcclusion.frontmostIsFullScreen(on: display.frame.cgRect)
            cachedOverlap = mode == .whenOverlapped
                && WindowOcclusion.windowsOverlap(dockRect: dockScreenRect(), excludingPID: ProcessInfo.processInfo.processIdentifier)
        }
        let input = AutoHideInput(pointerOverDock: pointerInRegions(p), pointerAtEdge: zone.insetBy(dx: -1, dy: -1).contains(p),
                                  isFullScreen: cachedFullScreen, isOverlapped: cachedOverlap,
                                  isPinnedOpen: pinnedOpen || store.isEditing || menuTracking)
        let visible = autoHide.update(input, now: now)
        if bridge.isRevealed != visible {
            bridge.isRevealed = visible
            // Widgets and pollers pause while every dock is hidden (change-only, cheap).
            ActivityMonitor.shared.setDock(display.id, revealed: visible)
        }
        rescheduleTimer()
    }

    private func dockScreenRect() -> CGRect {
        guard let first = regions.first else { return .zero }
        return screenRect(first)
    }
}

/// Hosting view for the dock: takes the first click, so an icon launches on a
/// single click even though Harbor (an agent app) is never active and the panel
/// is not key. Without this AppKit uses the first click to focus the window.
final class DockHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Window-server queries used by auto-hide (main actor: uses `NSScreen`).
@MainActor
enum WindowOcclusion {
    /// On-screen, normal-layer windows (CGWindowList, no permissions needed for bounds).
    private static func windowList() -> [[String: Any]] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
    }

    /// Converts a CG (top-left origin) window bounds dictionary to AppKit screen coordinates.
    private static func appKitRect(_ dict: [String: Any]) -> CGRect? {
        guard let b = dict[kCGWindowBounds as String] as? [String: Any],
              let rect = CGRect(dictionaryRepresentation: b as CFDictionary),
              let primary = NSScreen.screens.first else { return nil }
        return CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Whether the frontmost app shows a full-screen window on this display.
    ///
    /// Asks the window itself (`AXFullScreen`) when Harbor has Accessibility: on
    /// a MacBook with a camera notch full-screen windows stop below the notch, so
    /// they are shorter than the screen and a size check alone misses them. Without
    /// Accessibility: a window as wide as the screen, from its bottom edge to at
    /// most the notch/menu-bar height short of the top.
    static func frontmostIsFullScreen(on screen: CGRect) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier else { return false }
        if AXIsProcessTrusted() {
            let app = AXUIElementCreateApplication(front)
            AXUIElementSetMessagingTimeout(app, 0.2)
            var windowsValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsValue) == .success,
                  let windows = windowsValue as? [AXUIElement] else { return false }
            for window in windows {
                var full: CFTypeRef?
                guard AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &full) == .success,
                      (full as? Bool) == true else { continue }
                // On this display? (AX frames are top-left based; compare by width and x.)
                var posValue: CFTypeRef?, sizeValue: CFTypeRef?
                var pos = CGPoint.zero, size = CGSize.zero
                if AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posValue) == .success,
                   AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success {
                    AXValueGetValue(posValue as! AXValue, .cgPoint, &pos)
                    AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
                    if pos.x + size.width / 2 < screen.minX || pos.x + size.width / 2 > screen.maxX { continue }
                }
                return true
            }
            return false
        }
        let notchAllowance: CGFloat = NSScreen.screens.first { $0.frame == screen }.map { max($0.safeAreaInsets.top, 0) } ?? 0
        for w in windowList() {
            guard (w[kCGWindowOwnerPID as String] as? Int32) == front,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let r = appKitRect(w), screen.intersects(r) else { continue }
            let fullWidth = abs(r.width - screen.width) < 1
            let fromBottom = abs(r.minY - screen.minY) < 1
            let tallEnough = r.height >= screen.height - notchAllowance - 1
            if fullWidth && fromBottom && tallEnough && (notchAllowance > 0 || abs(r.height - screen.height) < 1) { return true }
        }
        return false
    }

    static func windowsOverlap(dockRect: CGRect, excludingPID: Int32) -> Bool {
        guard dockRect.width > 0 else { return false }
        for w in windowList() {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int32) != excludingPID,
                  let r = appKitRect(w) else { continue }
            if r.intersects(dockRect) { return true }
        }
        return false
    }
}
