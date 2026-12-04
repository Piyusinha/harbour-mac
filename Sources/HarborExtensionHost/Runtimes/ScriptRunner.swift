import Foundation

/// Runs an extension script and returns its stdout.
///
/// - Executable files run directly (shebang honoured); others run through `/bin/sh`.
/// - stdout and stderr are drained concurrently so a chatty script can't
///   deadlock on a full pipe.
/// - The process is terminated after `timeout` seconds.
enum ScriptRunner {
    enum Failure: LocalizedError {
        case launch(String)
        case timedOut(TimeInterval)
        case exit(Int32, String)

        var errorDescription: String? {
            switch self {
            case .launch(let why): return "Couldn't start the script: \(why)"
            case .timedOut(let t): return "The script took longer than \(Int(t)) s"
            case .exit(let code, let stderr):
                let msg = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return msg.isEmpty ? "The script exited with code \(code)" : String(msg.prefix(300))
            }
        }
    }

    /// What a successful run printed.
    struct Output {
        var stdout: Data
        /// Shown in the developer log panel (a script may write diagnostics here and still succeed).
        var stderr: Data
    }

    static func run(script: URL, workingDirectory: URL, environment: [String: String], timeout: TimeInterval = 10) async throws -> Data {
        try await runCapturing(script: script, workingDirectory: workingDirectory, environment: environment, timeout: timeout).stdout
    }

    static func runCapturing(script: URL, workingDirectory: URL, environment: [String: String], timeout: TimeInterval = 10) async throws -> Output {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Output, Error>) in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                if FileManager.default.isExecutableFile(atPath: script.path) {
                    process.executableURL = script
                } else {
                    process.executableURL = URL(fileURLWithPath: "/bin/sh")
                    process.arguments = [script.path]
                }
                process.currentDirectoryURL = workingDirectory
                process.environment = environment
                let out = Pipe(), err = Pipe()
                process.standardOutput = out
                process.standardError = err
                process.standardInput = FileHandle.nullDevice

                do { try process.run() } catch {
                    continuation.resume(throwing: Failure.launch(error.localizedDescription))
                    return
                }

                // Boxes: these values are written from other queues (Dispatch
                // closures are @Sendable, so captured vars can't be mutated).
                let timedOut = LockedValue(false)
                let errData = LockedValue(Data())
                let killer = DispatchWorkItem {
                    if process.isRunning { timedOut.set(true); process.terminate() }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    errData.set(err.fileHandleForReading.readDataToEndOfFile())
                    group.leave()
                }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                group.wait()
                killer.cancel()

                if timedOut.value {
                    continuation.resume(throwing: Failure.timedOut(timeout))
                } else if process.terminationStatus != 0 && outData.isEmpty {
                    continuation.resume(throwing: Failure.exit(process.terminationStatus, String(data: errData.value, encoding: .utf8) ?? ""))
                } else {
                    continuation.resume(returning: Output(stdout: outData, stderr: errData.value))
                }
            }
        }
    }
}

/// A tiny lock-protected value for sharing results between Dispatch closures.
final class LockedValue<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T { lock.lock(); defer { lock.unlock() }; return stored }
    func set(_ newValue: T) { lock.lock(); stored = newValue; lock.unlock() }
}
