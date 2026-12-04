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

    static func run(script: URL, workingDirectory: URL, environment: [String: String], timeout: TimeInterval = 10) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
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

                var timedOut = false
                let killer = DispatchWorkItem {
                    if process.isRunning { timedOut = true; process.terminate() }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

                var errData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    errData = err.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                group.wait()
                killer.cancel()

                if timedOut {
                    continuation.resume(throwing: Failure.timedOut(timeout))
                } else if process.terminationStatus != 0 && outData.isEmpty {
                    continuation.resume(throwing: Failure.exit(process.terminationStatus, String(data: errData, encoding: .utf8) ?? ""))
                } else {
                    continuation.resume(returning: outData)
                }
            }
        }
    }
}
