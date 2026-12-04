import SwiftUI
import HarborCore

/// Connects a `DockRootView` to the window that hosts it.
///
/// The window controller owns one bridge per dock panel. It tells the view
/// whether the dock is revealed (auto-hide) and receives the regions that must
/// accept mouse events, so clicks elsewhere pass through to the apps below.
@MainActor
public final class DockHostBridge: ObservableObject {
    /// False while auto-hidden; the view slides the dock off the edge.
    @Published public var isRevealed = true
    /// The panel's size, set by the host (also measured by the view as a fallback).
    @Published public var panelSize: CGSize = .zero
    /// Whether the pointer is inside an interactive region (set by the host).
    @Published public var pointerInside = false

    /// Called with the interactive regions in SwiftUI panel coordinates (top-left origin).
    public var onInteractiveRegionsChange: (([CGRect]) -> Void)?
    /// Called when the view needs the dock pinned open (editing, pop-up, menu, drag).
    public var onPinnedOpenChange: ((Bool) -> Void)?
    /// Opens the widget gallery in its own window. When nil the view presents a sheet.
    public var presentGallery: (() -> Void)?
    /// Opens the settings window.
    public var openSettings: (() -> Void)?
    /// The panel must become key (text fields in pop-overs, keyboard focus).
    public var requestKeyFocus: (() -> Void)?

    /// Keyboard focus (⌃F3): bumped by the host after it made the panel key; the
    /// view focuses the first item and shows the focus ring.
    @Published public private(set) var keyboardFocusRequests = 0
    /// Bumped by the host when the panel stops being key; the view drops keyboard focus.
    @Published public private(set) var keyboardFocusEnds = 0
    /// Gives the keyboard back to the app that had it (Escape with nothing open).
    public var endKeyboardFocus: (() -> Void)?

    /// Bumped by the host for an Escape no view handled (`DockPanel.cancelOperation`).
    @Published public private(set) var cancelRequests = 0
    public func requestCancel() { cancelRequests &+= 1 }

    public func focusFromKeyboard() { keyboardFocusRequests &+= 1 }
    public func keyboardFocusEnded() { keyboardFocusEnds &+= 1 }

    /// Bumped by the host when the user clicks outside Harbor; open pop-ups close.
    @Published public private(set) var outsideClicks = 0

    public init() {}

    /// Set by the view while a pop-up is open, so clicks elsewhere only cause a
    /// redraw when there is something to close.
    var hasOpenPopup = false

    public func reportOutsideClick() { if hasOpenPopup { outsideClicks &+= 1 } }

    private var lastRegions: [CGRect] = []
    private var lastPinned = false

    func report(regions: [CGRect]) {
        let rounded = regions.map { $0.integral }
        guard rounded != lastRegions else { return }
        lastRegions = rounded
        onInteractiveRegionsChange?(rounded)
    }

    func report(pinnedOpen: Bool) {
        guard pinnedOpen != lastPinned else { return }
        lastPinned = pinnedOpen
        onPinnedOpenChange?(pinnedOpen)
    }
}

/// Collects the frames of floating parts of the dock (pop-ups, toolbar) in the
/// panel coordinate space so they can be made clickable.
struct InteractiveRegionsKey: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value.append(contentsOf: nextValue()) }
}

extension View {
    /// Marks this view's frame as clickable in the dock panel.
    func dockInteractiveRegion() -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: InteractiveRegionsKey.self, value: [proxy.frame(in: .named(DockCoordinateSpace.panel))])
        })
    }
}

enum DockCoordinateSpace {
    static let panel = "harbor.dock.panel"
}
