import Foundation

/// Why Harbor started with third-party extensions paused.
public enum SafeModeReason: Hashable, Sendable {
    /// ⇧ Shift was held while Harbor launched (like Safe Boot on a Mac, or
    /// Firefox's troubleshoot mode).
    case shiftKey
    /// Harbor quit unexpectedly this many times in a row.
    case repeatedCrashes(Int)
}

/// Decides when Harbor starts in Safe Mode and what it says about it.
///
/// Safe Mode lasts one session and is never persisted: third-party (folder)
/// extensions are not activated, built-ins keep running, and the user's
/// enabled/disabled choices are left untouched, so a normal restart brings
/// everything back as it was.
public enum SafeModePolicy {
    /// Consecutive unclean exits that trigger Safe Mode on the next launch.
    public static let crashLimit = 2
    /// After this much uptime a session counts as stable and the consecutive
    /// crash count goes back to zero (a crash hours later isn't a crash loop).
    public static let stableUptime: TimeInterval = 120

    /// The consecutive crash count for this launch, from the stored count and
    /// whether the previous session ended without a clean exit.
    public static func consecutiveCrashes(previous: Int, previousSessionCrashed: Bool) -> Int {
        previousSessionCrashed ? max(0, previous) + 1 : 0
    }

    /// Reads the stored count (a decimal number; anything else is 0).
    public static func parseCount(_ text: String?) -> Int {
        guard let text, let n = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)), n > 0 else { return 0 }
        return n
    }

    /// Whether this launch is a Safe Mode session, and why. Shift wins when both apply.
    public static func reason(shiftHeld: Bool, consecutiveCrashes: Int) -> SafeModeReason? {
        if shiftHeld { return .shiftKey }
        if consecutiveCrashes >= crashLimit { return .repeatedCrashes(consecutiveCrashes) }
        return nil
    }

    /// Built-ins ship with Harbor and keep running; everything from the Extensions folder pauses.
    public static func pauses(isBuiltin: Bool) -> Bool { !isBuiltin }

    // MARK: Copy

    public static let bannerTitle = "Safe Mode — extensions paused"
    public static let restartTitle = "Restart Normally"

    public static func message(for reason: SafeModeReason) -> String {
        switch reason {
        case .shiftKey:
            return "You held Shift while Harbor started, so extensions from the Extensions folder are paused for this session. Built-in widgets still work."
        case .repeatedCrashes(let n):
            return "Harbor quit unexpectedly \(n) times in a row, so extensions from the Extensions folder are paused for this session. Built-in widgets still work."
        }
    }
}
