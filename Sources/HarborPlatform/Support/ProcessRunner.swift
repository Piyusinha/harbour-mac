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
        // Block on a semaphore signalled by the termination handler (no polling), and
        // drain both pipes concurrently so a chatty tool can't fill a 64 KB pipe
        // buffer and stall until the timeout.
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        let drained = DispatchGroup()
        let stdoutData = DataBox(), stderrData = DataBox()   // written on other queues, read after `drained`
        DispatchQueue.global(qos: .utility).async(group: drained) { stdoutData.data = out.fileHandleForReading.readDataToEndOfFile() }
        DispatchQueue.global(qos: .utility).async(group: drained) { stderrData.data = err.fileHandleForReading.readDataToEndOfFile() }
        do { try process.run() } catch {
            try? out.fileHandleForWriting.close(); try? err.fileHandleForWriting.close()
            throw RunError.launchFailed(executable)
        }
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = drained.wait(timeout: .now() + 1)
            throw RunError.timedOut(([executable] + arguments).joined(separator: " "))
        }
        drained.wait()
        let stdout = String(data: stdoutData.data, encoding: .utf8) ?? ""
        let stderr = String(data: stderrData.data, encoding: .utf8) ?? ""
        return Result(status: process.terminationStatus, stdout: stdout, stderr: stderr)
    }

    /// Runs an AppleScript through `osascript` (thread-safe, unlike NSAppleScript).
    @discardableResult
    public static func appleScript(_ source: String, timeout: TimeInterval = 15) throws -> Result {
        try run("/usr/bin/osascript", ["-e", source], timeout: timeout)
    }
}

/// A pipe's output, handed from a reader queue to the waiting caller. The
/// DispatchGroup wait orders the write before the read.
private final class DataBox: @unchecked Sendable {
    var data = Data()
}
