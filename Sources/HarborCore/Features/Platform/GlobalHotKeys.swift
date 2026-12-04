import Foundation

/// A system-wide keyboard shortcut: a virtual key code plus modifiers.
///
/// Modelled on sindresorhus/KeyboardShortcuts and soffes/HotKey (both MIT):
/// Carbon's `RegisterEventHotKey` takes the virtual key code and Carbon
/// modifier bits, so both are kept here, Foundation-only and testable.
public struct HotKeyCombo: Codable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    /// Virtual key code (`kVK_ANSI_D` = 2).
    public var keyCode: UInt32
    public var modifiers: Modifiers
    /// What the key prints, for display ("D").
    public var keyLabel: String

    public init(keyCode: UInt32, modifiers: Modifiers, keyLabel: String) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.keyLabel = keyLabel
    }

    /// Carbon modifier mask (`cmdKey` 0x100, `shiftKey` 0x200, `optionKey` 0x800, `controlKey` 0x1000).
    public var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if modifiers.contains(.command) { m |= 0x0100 }
        if modifiers.contains(.shift) { m |= 0x0200 }
        if modifiers.contains(.option) { m |= 0x0800 }
        if modifiers.contains(.control) { m |= 0x1000 }
        return m
    }

    /// Menu-style string in Apple's modifier order: ⌃⌥⇧⌘ then the key ("⌥⌘D").
    public var displayString: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s + keyLabel
    }

    /// `kVK_ANSI_D`.
    public static let keyCodeD: UInt32 = 0x02
    /// `kVK_F3`.
    public static let keyCodeF3: UInt32 = 0x63
}

/// Harbor's global shortcuts.
public enum HarborHotKeyAction: String, CaseIterable, Codable, Hashable, Sendable {
    /// Show or hide Harbor's dock (⌥⌘D, the shortcut macOS uses for Dock hiding).
    case toggleDock
    /// Enter or leave edit mode (⌥⇧⌘D).
    case toggleEditMode
    /// Move keyboard focus into the dock (⌃F3, the system's "Move focus to the
    /// Dock"). macOS keeps ⌃F3 for its own Dock unless that shortcut is turned off
    /// in System Settings › Keyboard › Keyboard Shortcuts › Keyboard; until then
    /// registration still succeeds but the system Dock gets the key first.
    case focusDock

    public var title: String {
        switch self {
        case .toggleDock: return "Show or hide Harbor"
        case .toggleEditMode: return "Edit the dock"
        case .focusDock: return "Move keyboard focus to the dock"
        }
    }

    public var defaultCombo: HotKeyCombo {
        switch self {
        case .toggleDock: return HotKeyCombo(keyCode: HotKeyCombo.keyCodeD, modifiers: [.option, .command], keyLabel: "D")
        case .toggleEditMode: return HotKeyCombo(keyCode: HotKeyCombo.keyCodeD, modifiers: [.option, .shift, .command], keyLabel: "D")
        case .focusDock: return HotKeyCombo(keyCode: HotKeyCombo.keyCodeF3, modifiers: [.control], keyLabel: "F3")
        }
    }

    /// Shortcuts to register for the given behaviour (none when turned off).
    public static func registrations(for behaviour: DockBehaviour) -> [(action: HarborHotKeyAction, combo: HotKeyCombo)] {
        guard behaviour.globalHotKeys else { return [] }
        return allCases.map { ($0, $0.defaultCombo) }
    }
}

public enum HotKeyError: Error, Equatable, LocalizedError {
    /// Another app already registered the same combination.
    case alreadyTaken(String)
    case failed(String, status: Int32)

    public var errorDescription: String? {
        switch self {
        case .alreadyTaken(let combo): return "\(combo) is already used by another app."
        case .failed(let combo, let status): return "Couldn't register \(combo) (error \(status))."
        }
    }
}
