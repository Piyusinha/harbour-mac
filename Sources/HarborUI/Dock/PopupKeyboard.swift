import SwiftUI
import HarborCore
import HarborDesign

/// Keyboard handling shared by the dock's pop-ups (folder, stack, window
/// previews): arrow keys move between items (`PopupKeyboardNavigation`),
/// Return/Space open the focused one, Escape closes the pop-up. With
/// `takesFocus` the first item is focused as soon as the pop-up appears, so the
/// keys work right away (the host has made the dock panel key).
struct PopupKeyboard: ViewModifier {
    let count: Int
    let columns: Int
    var focus: FocusState<Int?>.Binding
    let takesFocus: Bool
    /// The stack fan lists its first item nearest the dock, at the bottom: ↑ moves away from it.
    var upMovesForward = false
    let onActivate: (Int) -> Void
    let onClose: () -> Void

    func body(content: Content) -> some View {
        content
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { press in
                let arrows: [KeyEquivalent: DockKeyboardNavigation.Arrow] = [.leftArrow: .left, .rightArrow: .right, .upArrow: .up, .downArrow: .down]
                guard var arrow = arrows[press.key] else { return .ignored }
                if upMovesForward { arrow = arrow == .up ? .down : (arrow == .down ? .up : arrow) }
                guard let next = PopupKeyboardNavigation.target(from: focus.wrappedValue, arrow: arrow, count: count, columns: columns)
                else { return .ignored }
                focus.wrappedValue = next
                return .handled
            }
            .onKeyPress(keys: [.return, .space], phases: .down) { _ in
                guard let i = focus.wrappedValue, (0..<count).contains(i) else { return .ignored }
                onActivate(i)
                return .handled
            }
            .onExitCommand(perform: onClose)
            .onAppear {
                guard takesFocus, count > 0 else { return }
                // Items become focusable in this pass; focus lands on the next.
                Task { @MainActor in focus.wrappedValue = 0 }
            }
    }
}

extension View {
    /// Keyboard focus for one pop-up item: focusable while the pop-up has the
    /// keyboard, with the dock's focus ring (3 pt white + 3 pt blue) when focused.
    func popupFocusItem(_ index: Int, focus: FocusState<Int?>.Binding, enabled: Bool, cornerRadius: CGFloat) -> some View {
        self
            .focusable(enabled)
            .focused(focus, equals: index)
            .focusEffectDisabled()
            .overlay {
                if enabled && focus.wrappedValue == index { DockFocusRing(cornerRadius: cornerRadius) }
            }
    }
}
