import Foundation

/// What the auto-hide logic needs to know each time the pointer or the
/// frontmost window changes.
public struct AutoHideInput: Equatable, Sendable {
    /// Pointer is over the dock body (or one of its pop-ups).
    public var pointerOverDock: Bool
    /// Pointer is inside the thin reveal strip at the screen edge.
    public var pointerAtEdge: Bool
    /// The frontmost app is in full screen on this display.
    public var isFullScreen: Bool
    /// A window overlaps the area where the dock sits.
    public var isOverlapped: Bool
    /// Something requires the dock to stay put (edit mode, a menu, a drag, a pop-up).
    public var isPinnedOpen: Bool

    public init(pointerOverDock: Bool = false, pointerAtEdge: Bool = false, isFullScreen: Bool = false,
                isOverlapped: Bool = false, isPinnedOpen: Bool = false) {
        self.pointerOverDock = pointerOverDock; self.pointerAtEdge = pointerAtEdge
        self.isFullScreen = isFullScreen; self.isOverlapped = isOverlapped; self.isPinnedOpen = isPinnedOpen
    }
}

/// Pure auto-hide state machine (macOS Dock semantics).
///
/// ```
///  visible ──pointer leaves──▶ pendingHide ──hideDelay──▶ hidden
///     ▲                          │ pointer returns            │ pointer at edge
///     └──────────────────────────┘                            ▼
///     ◀──────────────────revealDelay──────────────── pendingReveal
/// ```
/// The caller feeds inputs with the current time and schedules a timer for
/// `nextDeadline` so delayed transitions fire without further input.
public struct AutoHideController: Sendable {
    public enum State: Equatable, Sendable {
        case visible
        case pendingHide(deadline: Date)
        case hidden
        case pendingReveal(deadline: Date)
    }

    public var mode: AutoHideMode
    public var revealDelay: TimeInterval
    public var hideDelay: TimeInterval
    public private(set) var state: State = .visible
    public private(set) var lastInput = AutoHideInput()

    public init(mode: AutoHideMode, revealDelay: TimeInterval = 0.15, hideDelay: TimeInterval = 0.6) {
        self.mode = mode; self.revealDelay = max(0, revealDelay); self.hideDelay = max(0, hideDelay)
    }

    public init(behaviour: DockBehaviour) {
        self.init(mode: behaviour.autoHide, revealDelay: behaviour.revealDelay, hideDelay: behaviour.hideDelay)
    }

    /// Whether the dock is drawn on screen (pending states keep their current look).
    public var isVisible: Bool {
        switch state { case .visible, .pendingHide: return true; case .hidden, .pendingReveal: return false }
    }

    /// When the next timed transition is due, if any.
    public var nextDeadline: Date? {
        switch state {
        case .pendingHide(let d), .pendingReveal(let d): return d
        case .visible, .hidden: return nil
        }
    }

    /// Whether hiding applies at all given the mode and context.
    public func wantsToHide(_ input: AutoHideInput) -> Bool {
        if input.isPinnedOpen { return false }
        switch mode {
        case .never: return false
        case .always: return true
        case .whenOverlapped: return input.isOverlapped || input.isFullScreen
        case .fullScreenOnly: return input.isFullScreen
        }
    }

    /// Advances the machine. Returns the new visibility.
    @discardableResult
    public mutating func update(_ input: AutoHideInput, now: Date) -> Bool {
        lastInput = input
        guard wantsToHide(input) else { state = .visible; return true }
        let engaged = input.pointerOverDock || (input.pointerAtEdge && isVisible)

        switch state {
        case .visible:
            if !engaged { state = hideDelay == 0 ? .hidden : .pendingHide(deadline: now + hideDelay) }
        case .pendingHide(let deadline):
            if engaged { state = .visible }
            else if now >= deadline { state = .hidden }
        case .hidden:
            if input.pointerAtEdge || input.pointerOverDock {
                state = revealDelay == 0 ? .visible : .pendingReveal(deadline: now + revealDelay)
            }
        case .pendingReveal(let deadline):
            if !(input.pointerAtEdge || input.pointerOverDock) { state = .hidden }
            else if now >= deadline { state = .visible }
        }
        // A zero-length pending state resolves immediately.
        if case .pendingReveal(let d) = state, now >= d { state = .visible }
        return isVisible
    }

    /// Re-evaluates timed transitions with the last input (call from a timer).
    @discardableResult
    public mutating func tick(now: Date) -> Bool { update(lastInput, now: now) }

    /// Forces the dock visible (e.g. a keyboard shortcut) until the pointer leaves.
    public mutating func reveal() { state = .visible }
}

/// How often a dock window must re-check the pointer and the window list when no
/// mouse event arrives. The global mouse-moved monitor drives everything else, so
/// an idle dock with nothing pending needs no timer at all.
public enum DockPointerPolling {
    /// Fast re-check while the panel accepts clicks or a delayed transition is pending.
    public static let activeInterval: TimeInterval = 0.1
    /// Window-list re-check for the modes that depend on other apps' windows.
    public static let windowCheckInterval: TimeInterval = 1

    /// - Parameters:
    ///   - pointerInside: the panel currently accepts mouse events (an inactive app
    ///     then receives neither global nor local mouse-moved events).
    ///   - transitionPending: auto-hide has a hide/reveal deadline.
    ///   - mode: auto-hide mode. Overlap detection needs a periodic look at the window
    ///     list because windows move without notifying Harbor. Full screen doesn't:
    ///     entering or leaving it always switches Space, so the host re-checks on
    ///     `activeSpaceDidChange` / app activation instead of polling.
    ///   - userPresent: false while asleep or locked: nothing to do then.
    /// - Returns: the timer interval, or nil for no timer.
    public static func interval(pointerInside: Bool, transitionPending: Bool, mode: AutoHideMode, userPresent: Bool) -> TimeInterval? {
        guard userPresent else { return nil }
        if pointerInside || transitionPending { return activeInterval }
        switch mode {
        case .whenOverlapped: return windowCheckInterval
        case .fullScreenOnly, .never, .always: return nil
        }
    }

    /// Whether the window list must be consulted at all for this mode.
    public static func needsWindowChecks(_ mode: AutoHideMode) -> Bool {
        mode == .whenOverlapped || mode == .fullScreenOnly
    }
}
