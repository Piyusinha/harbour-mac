import Foundation
import HarborCore

/// Hides the macOS Dock while Harbor runs and restores the user's settings.
///
/// The Dock process is never killed for good: it also runs Mission Control,
/// Launchpad and app badges. Instead it is set to auto-hide with a 1000 s
/// reveal delay (the approach used by uBar, LaunchMe and others), then
/// restarted with `killall Dock` so the change applies.
///
/// The original values are saved in `UserDefaults` *before* the first change
/// and kept until restored, so a crash or force-quit can be repaired on the
/// next launch (`restoreIfNeededAfterCrash`).
public final class SystemDockController: SystemDockControlling {
    private let defaults: UserDefaults
    private let logger: HarborLogger
    private static let snapshotKey = "harbor.systemDock.originalSnapshot"

    public init(defaults: UserDefaults = .standard, logger: HarborLogger = OSLogLogger()) {
        self.defaults = defaults; self.logger = logger
    }

    public var isSystemDockHidden: Bool {
        savedSnapshot != nil && SystemDockDefaults.looksHiddenByHarbor(autohide: readBool("autohide"), delay: readNumber("autohide-delay"))
    }

    public func setSystemDockHidden(_ hidden: Bool) throws {
        if hidden {
            if savedSnapshot == nil {
                let autohide = readBool("autohide"), delay = readNumber("autohide-delay")
                // If the Dock already looks hidden by us (e.g. snapshot lost), assume macOS defaults.
                let orientation = readOutput("orientation")?.trimmingCharacters(in: .whitespacesAndNewlines)
                let snapshot = SystemDockDefaults.looksHiddenByHarbor(autohide: autohide, delay: delay)
                    ? SystemDockSnapshot(autohide: nil, autohideDelay: nil, autohideTimeModifier: nil)
                    : SystemDockSnapshot(autohide: autohide, autohideDelay: delay, autohideTimeModifier: readNumber("autohide-time-modifier"),
                                         orientation: orientation, orientationSaved: true)
                try save(snapshot)
            }
            try apply(SystemDockDefaults.hideCommands())
            logger.info("System Dock hidden", category: "system-dock")
        } else {
            try restoreOriginalState()
        }
    }

    public func restoreOriginalState() throws {
        guard let snapshot = savedSnapshot else { return }
        try apply(SystemDockDefaults.restoreCommands(to: snapshot))
        defaults.removeObject(forKey: Self.snapshotKey)
        logger.info("System Dock restored", category: "system-dock")
    }

    public func alignHiddenDock(to position: DockPosition) throws {
        guard var snapshot = savedSnapshot else { return }        // only while Harbor hides the Dock
        let current = readOutput("orientation")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = SystemDockDefaults.orientation(for: position)
        guard current != target else { return }
        // Older snapshots don't know the original edge: it's still the current one.
        if snapshot.orientationSaved != true {
            snapshot.orientation = current
            snapshot.orientationSaved = true
            try save(snapshot)
        }
        try apply([SystemDockDefaults.alignCommand(to: position)])
        logger.info("Hidden system Dock moved to the \(target) edge (window animations follow Harbor)", category: "system-dock")
    }

    /// Call early at launch: if the previous session didn't restore (crash),
    /// put the Dock back before deciding whether to hide it again.
    public func restoreIfNeededAfterCrash() {
        guard savedSnapshot != nil else { return }
        do { try restoreOriginalState() } catch { logger.error("Crash restore failed: \(error)", category: "system-dock") }
    }

    // MARK: Private

    private var savedSnapshot: SystemDockSnapshot? {
        guard let data = defaults.data(forKey: Self.snapshotKey) else { return nil }
        return try? JSONDecoder().decode(SystemDockSnapshot.self, from: data)
    }

    private func save(_ s: SystemDockSnapshot) throws {
        defaults.set(try JSONEncoder().encode(s), forKey: Self.snapshotKey)
    }

    private func readOutput(_ key: String) -> String? {
        guard let r = try? ProcessRunner.run("/usr/bin/defaults", ["read", SystemDockDefaults.domain, key]), r.succeeded else { return nil }
        return r.stdout
    }

    private func readBool(_ key: String) -> Bool? { readOutput(key).flatMap(SystemDockDefaults.parseBool) }
    private func readNumber(_ key: String) -> Double? { readOutput(key).flatMap(SystemDockDefaults.parseNumber) }

    private func apply(_ commands: [SystemDockDefaults.Command]) throws {
        for c in commands {
            let r = try ProcessRunner.run("/usr/bin/defaults", c)
            // `defaults delete` fails harmlessly when the key is already absent.
            if !r.succeeded && c.first != "delete" {
                throw SystemDockError.defaultsFailed(c.joined(separator: " "), r.stderr)
            }
        }
        try ProcessRunner.run("/usr/bin/killall", ["Dock"])
    }

    public enum SystemDockError: Error, LocalizedError {
        case defaultsFailed(String, String)
        public var errorDescription: String? {
            switch self { case .defaultsFailed(let cmd, let err): return "defaults \(cmd) failed: \(err)" }
        }
    }
}
