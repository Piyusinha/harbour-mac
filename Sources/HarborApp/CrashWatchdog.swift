import Foundation
import HarborCore

/// Makes sure the system Dock comes back if Harbor dies without cleaning up.
///
/// Two layers:
/// 1. A tiny detached shell process waits for Harbor's PID to exit. If the
///    "running" marker still exists (no clean shutdown), it removes the 1000 s
///    `autohide-delay` and the 0 s `autohide-time-modifier` and restarts the
///    Dock, so the user is never left without a Dock after a crash or
///    force-quit (it stays auto-hiding until Harbor's next launch restores the
///    exact original values).
/// 2. On the next launch, `SystemDockController.restoreIfNeededAfterCrash()`
///    restores the user's exact original settings from the saved snapshot.
@MainActor
final class CrashWatchdog {
    private let markerURL: URL
    private let crashCountURL: URL
    private let logger: HarborLogger
    private var guardian: Process?
    private var stableTimer: Timer?

    init(directory: URL, logger: HarborLogger) {
        markerURL = directory.appendingPathComponent("running.marker")
        crashCountURL = directory.appendingPathComponent("crash-count")
        self.logger = logger
    }

    /// True if the previous session ended without `markCleanExit()`.
    var previousSessionCrashed: Bool { FileManager.default.fileExists(atPath: markerURL.path) }

    /// Unclean exits in a row, including the previous session. Call once at
    /// launch, before `markRunning()`; it stores the new count. The count goes
    /// back to zero after a clean exit or `SafeModePolicy.stableUptime` of uptime.
    func recordLaunch() -> Int {
        let previous = SafeModePolicy.parseCount(try? String(contentsOf: crashCountURL, encoding: .utf8))
        let count = SafeModePolicy.consecutiveCrashes(previous: previous, previousSessionCrashed: previousSessionCrashed)
        writeCrashCount(count)
        if count > 0 {
            let t = Timer(timeInterval: SafeModePolicy.stableUptime, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.resetCrashCount() }
            }
            RunLoop.main.add(t, forMode: .common)
            stableTimer = t
        }
        return count
    }

    /// Forget earlier crashes (stable session, clean exit, or "Restart Normally").
    func resetCrashCount() {
        stableTimer?.invalidate()
        stableTimer = nil
        try? FileManager.default.removeItem(at: crashCountURL)
    }

    private func writeCrashCount(_ count: Int) {
        if count == 0 { try? FileManager.default.removeItem(at: crashCountURL); return }
        try? FileManager.default.createDirectory(at: crashCountURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "\(count)".write(to: crashCountURL, atomically: true, encoding: .utf8)
    }

    func markRunning() {
        let pid = ProcessInfo.processInfo.processIdentifier
        try? FileManager.default.createDirectory(at: markerURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "\(pid)".write(to: markerURL, atomically: true, encoding: .utf8)
        startGuardian(pid: pid)
    }

    func markCleanExit() {
        try? FileManager.default.removeItem(at: markerURL)
        resetCrashCount()
        guardian?.terminate()
    }

    private func startGuardian(pid: Int32) {
        // Arguments are passed positionally ($1, $2), never interpolated into the script.
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 2; done
        # Only undo Harbor's own hiding (1000 s delay); a user's own Dock tweaks
        # are left alone when Harbor wasn't hiding the Dock.
        if [ -f "$2" ]; then
          case "$(/usr/bin/defaults read com.apple.dock autohide-delay 2>/dev/null)" in
            1000*)
              /usr/bin/defaults delete com.apple.dock autohide-delay 2>/dev/null
              /usr/bin/defaults delete com.apple.dock autohide-time-modifier 2>/dev/null
              /usr/bin/killall Dock 2>/dev/null ;;
          esac
        fi
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "harbor-watchdog", "\(pid)", markerURL.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            guardian = p
        } catch {
            logger.warning("Couldn't start the Dock watchdog: \(error)", category: "watchdog")
        }
    }
}
