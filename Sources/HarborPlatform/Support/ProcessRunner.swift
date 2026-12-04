import Foundation

/// Runs short command-line tools (`defaults`, `killall`, `osascript`) synchronously.
/// Never call from the main thread for anything that may block for long.
public enum ProcessRunner {
    public struct Result: Sendable {
        public var status: Int32
        public var stdout: String
        public var stderr: String
        public var succeeded: Bool { status == 0 }
    }

    public enum RunError: Error, LocalizedError {
        case launchFailed(String)
        case timedOut(String)
        public var errorDescription: String? {
            switch self {
            case .launchFailed(let m): return "Couldn't run \(m)"
            case .timedOut(let m): return "\(m) took too long"
            }
        }
    }

    @discardableResult
    public static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 10) throws -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { throw RunError.launchFailed(executable) }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline { usleep(10_000) }
        if process.isRunning {
            process.terminate()
            throw RunError.timedOut(([executable] + arguments).joined(separator: " "))
        }
        let stdout = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return Result(status: process.terminationStatus, stdout: stdout, stderr: stderr)
    }

    /// Runs an AppleScript through `osascript` (thread-safe, unlike NSAppleScript).
    @discardableResult
    public static func appleScript(_ source: String, timeout: TimeInterval = 15) throws -> Result {
        try run("/usr/bin/osascript", ["-e", source], timeout: timeout)
    }
}
