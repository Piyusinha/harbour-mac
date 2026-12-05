import SwiftUI
import HarborCore

/// Transient, view-only state of one dock (hover, pop-ups, animations, drags).
/// Persistent state lives in `DockStore`.
@MainActor
final class DockInteractionModel: ObservableObject {
    enum Popup: Equatable {
        case folder(UUID)
        case stack(UUID)
        case windows(UUID, pid: Int32)
        case widgetStyle(UUID)
        /// The overflow stack of running apps that didn't fit.
        case overflow(UUID)
        /// An extension dock item's panel (e.g. the Agents panel).
        case extensionPanel(UUID)
        /// An extension's hover card (opens on hover like window previews).
        case hoverCard(UUID)

        var itemID: UUID {
            switch self {
            case .folder(let id), .stack(let id), .windows(let id, _), .widgetStyle(let id), .overflow(let id), .extensionPanel(let id),
                 .hoverCard(let id): return id
            }
        }
    }

    @Published var pointer: CGPoint?
    @Published var popup: Popup?
    @Published var launchStarts: [UUID: Date] = [:]
    @Published var attentionStarts: [String: Date] = [:]
    @Published var dragging: UUID?
    @Published var dragLocation: CGPoint?
    @Published var dropTargetItem: UUID?
    @Published var isDropTargetingDock = false
    @Published var showingGallery = false
    @Published var contextMenuOpen = false
    /// The dock has keyboard focus (⌃F3): items are focusable and the dock stays up.
    @Published var keyboardActive = false

    /// The compact widget shown at full size (pointer over it), if any.
    @Published var expandedWidget: UUID?
    private var widgetTask: Task<Void, Never>?

    private var previewTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?

    var isPinnedOpen: Bool { popup != nil || dragging != nil || isDropTargetingDock || dropTargetItem != nil || showingGallery || contextMenuOpen || keyboardActive }

    // MARK: Pop-ups

    func toggle(_ p: Popup) {
        cancelPendingPreview()
        withAnimation(DesignTokensProxy.popover) { popup = (popup == p) ? nil : p }
    }

    func close() {
        cancelPendingPreview()
        withAnimation(DesignTokensProxy.popover) { popup = nil }
    }

    /// Opens window previews after `delay` unless cancelled by leaving the icon.
    func schedulePreview(itemID: UUID, pid: Int32, delay: TimeInterval) {
        closeTask?.cancel()
        if case .windows(let current, _) = popup, current == itemID { return }
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            // Don't replace a folder/stack pop-up the user opened.
            switch self.popup {
            case .folder?, .stack?, .widgetStyle?, .overflow?, .extensionPanel?: return
            default: break
            }
            withAnimation(DesignTokensProxy.popover) { self.popup = .windows(itemID, pid: pid) }
        }
    }

    func cancelPendingPreview() { previewTask?.cancel(); previewTask = nil }

    /// Opens an extension's hover card after `delay`, like window previews.
    func scheduleHoverCard(itemID: UUID, delay: TimeInterval) {
        closeTask?.cancel()
        if case .hoverCard(let current) = popup, current == itemID { return }
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            switch self.popup {
            case .folder?, .stack?, .widgetStyle?, .overflow?, .extensionPanel?: return
            default: break
            }
            withAnimation(DesignTokensProxy.popover) { self.popup = .hoverCard(itemID) }
        }
    }

    var showsHoverPopup: Bool {
        switch popup { case .windows?, .hoverCard?: return true; default: return false }
    }

    /// Closes window previews shortly after the pointer leaves both icon and pop-up.
    func scheduleClosePreviews() {
        cancelPendingPreview()
        guard showsHoverPopup else { return }
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.showsHoverPopup { withAnimation(DesignTokensProxy.popover) { self.popup = nil } }
        }
    }

    func keepPreviewsOpen() { closeTask?.cancel() }

    // MARK: Compact widgets

    /// The pointer is over widget `id` (nil: over something else or outside).
    /// Opens after a short dwell so sweeping across the dock doesn't pop every
    /// widget open; closes a little later so moving onto its buttons is safe.
    func hoverWidget(_ id: UUID?) {
        guard id != expandedWidget else { widgetTask?.cancel(); return }
        widgetTask?.cancel()
        let delay: Double = id == nil ? 0.35 : (expandedWidget == nil ? 0.18 : 0.12)
        widgetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            withAnimation(DesignTokensProxy.widgetExpand) { self.expandedWidget = id }
        }
    }

    func collapseWidgetNow() {
        widgetTask?.cancel()
        if expandedWidget != nil { withAnimation(DesignTokensProxy.widgetExpand) { expandedWidget = nil } }
    }

    // MARK: Bounces

    /// Longest a launch bounce runs: apps that never show up as running
    /// (the Apps launcher, menu bar apps, overlays) would otherwise bounce forever.
    static let maxLaunchBounce: TimeInterval = 4

    func startLaunchBounce(_ id: UUID, at date: Date = Date()) {
        launchStarts[id] = date
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.maxLaunchBounce * 1_000_000_000))
            // Only the bounce this call started (a newer click restarts the clock).
            if let self, self.launchStarts[id] == date { self.launchStarts[id] = nil }
        }
    }
    func stopLaunchBounce(_ id: UUID) { launchStarts[id] = nil }

    /// Starts attention bounces for newly-attentive apps; forgets ones that stopped.
    func syncAttention(_ bundleIDs: Set<String>, now: Date = Date()) {
        for id in bundleIDs where attentionStarts[id] == nil { attentionStarts[id] = now }
        for id in attentionStarts.keys where !bundleIDs.contains(id) { attentionStarts[id] = nil }
    }
}

/// Animation constants used by the model without importing the design module
/// into non-UI code paths.
enum DesignTokensProxy {
    static let popover = Animation.spring(response: 0.32, dampingFraction: 0.86)
    /// Compact widget opening/closing: a soft spring with a hint of overshoot.
    static let widgetExpand = Animation.spring(response: 0.38, dampingFraction: 0.8)
}
