import Foundation
import HarborCore

/// Makes sure the system Dock comes back if Harbor dies without cleaning up.
///
/// Two layers:
/// 1. A tiny detached shell process waits for Harbor's PID to exit. If the
///    "running" marker still exists (no clean shutdown), it removes the 1000 s
///    `autohide-delay` and restarts the Dock, so the user is never left without
///    a Dock after a crash or force-quit.
/// 2. On the next launch, `SystemDockController.restoreIfNeededAfterCrash()`
///    restores the user's exact original settings from the saved snapshot.
@MainActor
final class CrashWatchdog {
    private let markerURL: URL
    private let logger: HarborLogger
    private var guardian: Process?

    init(directory: URL, logger: HarborLogger) {
        markerURL = directory.appendingPathComponent("running.marker")
        self.logger = logger
    }

    /// True if the previous session ended without `markCleanExit()`.
    var previousSessionCrashed: Bool { FileManager.default.fileExists(atPath: markerURL.path) }

    func markRunning() {
        let pid = ProcessInfo.processInfo.processIdentifier
        try? FileManager.default.createDirectory(at: markerURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "\(pid)".write(to: markerURL, atomically: true, encoding: .utf8)
        startGuardian(pid: pid)
    }

    func markCleanExit() {
        try? FileManager.default.removeItem(at: markerURL)
        guardian?.terminate()
    }

    private func startGuardian(pid: Int32) {
        // Arguments are passed positionally ($1, $2), never interpolated into the script.
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 2; done
        if [ -f "$2" ]; then
          /usr/bin/defaults delete com.apple.dock autohide-delay 2>/dev/null
          /usr/bin/killall Dock 2>/dev/null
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
