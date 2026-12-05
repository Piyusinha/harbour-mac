import AppKit

/// Borderless, transparent, non-activating panel that hosts one dock.
///
/// Approach informed by open-source dock/preview apps (e.g. DockDoor, GPL-3,
/// ideas only): `.nonactivatingPanel` so clicking the dock never steals focus
/// from the frontmost app, joins all Spaces, and stays out of window cycling.
final class DockPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isFloatingPanel = true
        isMovable = false
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        isReleasedWhenClosed = false
        // Transient: macOS hides the dock during Mission Control / App Exposé, where it
        // would cover window previews next to the system Dock (which always shows there).
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        level = DockPanel.dockLevel
        // Start click-through; the controller enables events over the dock only.
        ignoresMouseEvents = true
        setAccessibilitySubrole(.floatingWindow)
        setAccessibilityLabel("Harbor Dock")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("DockPanel is created in code") }

    /// Same level as the system Dock, so menus and alerts appear above it.
    static var dockLevel: NSWindow.Level { NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow))) }
    /// Used when "Keep above full-screen apps" is on.
    static var raisedLevel: NSWindow.Level { .statusBar }

    // Allow key status for text fields in pop-overs and keyboard navigation,
    // without activating the app (non-activating panel).
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Escape that no SwiftUI view handled (nothing focused yet, e.g. a pop-up
    /// or edit mode opened with the mouse): the dock closes what's open.
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) {
        if let onCancel { onCancel() } else { super.cancelOperation(sender) }
    }
}
