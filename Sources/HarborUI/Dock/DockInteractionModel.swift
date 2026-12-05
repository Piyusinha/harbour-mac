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

        var itemID: UUID {
            switch self { case .folder(let id), .stack(let id), .windows(let id, _), .widgetStyle(let id), .overflow(let id): return id }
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
            case .folder?, .stack?, .widgetStyle?, .overflow?: return
            default: break
            }
            withAnimation(DesignTokensProxy.popover) { self.popup = .windows(itemID, pid: pid) }
        }
    }

    func cancelPendingPreview() { previewTask?.cancel(); previewTask = nil }

    /// Closes window previews shortly after the pointer leaves both icon and pop-up.
    func scheduleClosePreviews() {
        cancelPendingPreview()
        guard case .windows? = popup else { return }
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            if case .windows? = self.popup { withAnimation(DesignTokensProxy.popover) { self.popup = nil } }
        }
    }

    func keepPreviewsOpen() { closeTask?.cancel() }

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
}
