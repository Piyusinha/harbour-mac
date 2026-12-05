import Foundation

// Adapted from Speak (https://github.com/mugoosse/speak), Sources/speak/Config.swift
// (`Modifier`, `Shortcut`). Copyright (C) 2026 Maxime Goossens. Licensed under the
// GNU Affero General Public License v3.0; see LICENSES/AGPL-3.0.txt and
// THIRD_PARTY_NOTICES.md. Modified for Harbor on 2026-12-06: fixed presets chosen in
// Settings instead of a recorder, Foundation-only so it is unit tested.

/// The chord that starts and stops dictation.
///
/// Two shapes, matched differently. A **modifier chord** (fn + left ⇧) never
/// arrives as a key-down, so it is matched on flag changes against the
/// device-dependent bits that tell left from right. A **key chord** (⌥ Space)
/// is matched on the key-down, against the ordinary modifier flags, and the
/// key is swallowed so the character isn't typed.
public struct DictationShortcut: Equatable, Sendable {
    public enum Trigger: Equatable, Sendable {
        /// Device-dependent modifier bits, all held and nothing else tracked.
        case modifiers(UInt64)
        /// A virtual key code plus device-independent modifier flags.
        case key(code: Int, flags: UInt64)
    }

    public var name: String
    public var trigger: Trigger

    public init(name: String, trigger: Trigger) { self.name = name; self.trigger = trigger }

    // MARK: Event flag bits (CGEventFlags raw values; Foundation-only copies)

    /// Device-dependent bits: these tell left from right, which `NSEvent` can't.
    public enum Bit {
        public static let fn: UInt64 = 0x0080_0000          // maskSecondaryFn
        public static let leftShift: UInt64 = 0x0000_0002
        public static let rightShift: UInt64 = 0x0000_0004
        public static let leftControl: UInt64 = 0x0000_0001
        public static let rightControl: UInt64 = 0x0000_2000
        public static let leftOption: UInt64 = 0x0000_0020
        public static let rightOption: UInt64 = 0x0000_0040
        public static let leftCommand: UInt64 = 0x0000_0008
        public static let rightCommand: UInt64 = 0x0000_0010
        /// Every bit a modifier chord is compared on, so Caps Lock and friends are ignored.
        public static let tracked: UInt64 = fn | leftShift | rightShift | leftControl | rightControl
            | leftOption | rightOption | leftCommand | rightCommand
    }

    /// Device-independent flags, for key chords.
    public enum Flag {
        public static let shift: UInt64 = 0x0002_0000
        public static let control: UInt64 = 0x0004_0000
        public static let option: UInt64 = 0x0008_0000
        public static let command: UInt64 = 0x0010_0000
        public static let all: UInt64 = shift | control | option | command
    }

    /// Escape: cancels a recording that is under way.
    public static let escapeKeyCode = 53

    // MARK: Presets

    public static let fnShift = DictationShortcut(name: "fn + left ⇧", trigger: .modifiers(Bit.fn | Bit.leftShift))
    public static let rightOption = DictationShortcut(name: "Right ⌥", trigger: .modifiers(Bit.rightOption))
    public static let rightCommand = DictationShortcut(name: "Right ⌘", trigger: .modifiers(Bit.rightCommand))
    public static let controlOption = DictationShortcut(name: "⌃ + ⌥", trigger: .modifiers(Bit.leftControl | Bit.leftOption))
    public static let optionSpace = DictationShortcut(name: "⌥ + Space", trigger: .key(code: 49, flags: Flag.option))

    /// What Settings offers, default first.
    public static let presets: [DictationShortcut] = [fnShift, rightOption, rightCommand, controlOption, optionSpace]
    public static let `default` = fnShift

    /// The preset a Settings value names; the default for anything unknown.
    public static func named(_ name: String?) -> DictationShortcut {
        presets.first { $0.name == name } ?? .default
    }

    public var usesKey: Bool { if case .key = trigger { return true }; return false }

    /// A lone modifier fires every time you reach for it; Settings says so.
    public var isLoneModifier: Bool {
        if case .modifiers(let bits) = trigger { return bits.nonzeroBitCount == 1 }
        return false
    }

    // MARK: Matching

    /// For flag changes: true while exactly this modifier chord is held
    /// (fn + ⇧ doesn't also fire on fn + ⇧ + ⌘).
    public func matchesModifiers(_ flags: UInt64) -> Bool {
        guard case .modifiers(let bits) = trigger else { return false }
        return flags & Bit.tracked == bits
    }

    /// For key-downs: true for this key with exactly these modifiers.
    public func matchesKey(code: Int, flags: UInt64) -> Bool {
        guard case .key(let c, let f) = trigger else { return false }
        return c == code && flags & Flag.all == f
    }
}

/// Turns a stream of modifier flag changes into presses of a modifier chord.
///
/// The chord fires once when it becomes fully held, and only again after it
/// was let go, so holding it doesn't toggle dictation on and off.
public struct DictationChordLatch: Sendable {
    private var latched = false
    public init() {}

    /// Returns true when this flag change is a new press of `shortcut`.
    public mutating func flagsChanged(_ flags: UInt64, shortcut: DictationShortcut) -> Bool {
        if shortcut.matchesModifiers(flags) {
            if latched { return false }
            latched = true
            return true
        }
        latched = false
        return false
    }
}
