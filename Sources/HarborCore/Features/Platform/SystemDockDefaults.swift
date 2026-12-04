import Foundation

/// The user's original system Dock settings, saved before Harbor hides the Dock
/// so they can be restored on quit, crash recovery or "Restore system Dock".
public struct SystemDockSnapshot: Codable, Hashable, Sendable {
    /// `nil` means the key was absent (macOS default).
    public var autohide: Bool?
    public var autohideDelay: Double?
    public var autohideTimeModifier: Double?

    public init(autohide: Bool?, autohideDelay: Double?, autohideTimeModifier: Double? = nil) {
        self.autohide = autohide; self.autohideDelay = autohideDelay; self.autohideTimeModifier = autohideTimeModifier
    }
}

/// Pure planner for the `defaults` invocations that hide/restore the system Dock.
///
/// Approach used by most dock replacements: keep the Dock process alive (it owns
/// Mission Control, Launchpad and app badges) but make it auto-hide with an
/// effectively infinite reveal delay.
public enum SystemDockDefaults {
    public static let domain = "com.apple.dock"
    /// Long enough that the Dock never reveals when the pointer touches the edge.
    public static let hiddenDelay: Double = 1000

    /// A `defaults` command: arguments for `/usr/bin/defaults`.
    public typealias Command = [String]

    public static func hideCommands() -> [Command] {
        [["write", domain, "autohide", "-bool", "true"],
         ["write", domain, "autohide-delay", "-float", String(hiddenDelay)],
         ["write", domain, "autohide-time-modifier", "-float", "0"]]
    }

    public static func restoreCommands(to snapshot: SystemDockSnapshot) -> [Command] {
        var cmds: [Command] = []
        if let a = snapshot.autohide { cmds.append(["write", domain, "autohide", "-bool", a ? "true" : "false"]) }
        else { cmds.append(["delete", domain, "autohide"]) }
        if let d = snapshot.autohideDelay { cmds.append(["write", domain, "autohide-delay", "-float", String(d)]) }
        else { cmds.append(["delete", domain, "autohide-delay"]) }
        if let t = snapshot.autohideTimeModifier { cmds.append(["write", domain, "autohide-time-modifier", "-float", String(t)]) }
        else { cmds.append(["delete", domain, "autohide-time-modifier"]) }
        return cmds
    }

    /// Whether current Dock values look like Harbor's hidden state.
    public static func looksHiddenByHarbor(autohide: Bool?, delay: Double?) -> Bool {
        autohide == true && (delay ?? 0) >= hiddenDelay - 0.5
    }

    /// Parses `defaults read` output for a numeric or boolean key ("1", "0", "0.5").
    public static func parseNumber(_ output: String) -> Double? {
        Double(output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func parseBool(_ output: String) -> Bool? {
        switch output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes": return true
        case "0", "false", "no": return false
        default: return nil
        }
    }
}
