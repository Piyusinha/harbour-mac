import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Runs an extension script and returns its stdout.
///
/// - Executable files run directly (shebang honoured); others run through `/bin/sh`.
///   Widget refreshes pass no arguments; tap/drop hooks pass theirs (`ScriptInvocation`)
///   as an argument array, never through a shell. The environment is scrubbed
///   (`ExtensionPolicy.scriptEnvironment`).
/// - stdout and stderr are drained concurrently so a chatty script can't
///   deadlock on a full pipe; each is capped (`maxOutputBytes`, `maxErrorBytes`).
///   Past the cap the script is killed and the output kept so far is used.
/// - After `timeout` seconds the script gets SIGTERM, then SIGKILL a second later.
/// - Foundation starts the script in its own process group; Harbor signals the
///   whole group, so children (`sleep 999 &`, a backgrounded server) die with it
///   and can't keep the pipes, and the run, open.
///
/// Lives in HarborCore (Foundation only) so the `harbor` developer CLI runs scripts
/// exactly like the app does.
public enum ScriptRunner {
    public enum Failure: LocalizedError {
        case launch(String)
        case timedOut(TimeInterval)
        case exit(Int32, String)

        public var errorDescription: String? {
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
    public struct Output: Sendable {
        public var stdout: Data
        /// Shown in the developer log panel (a script may write diagnostics here and still succeed).
        public var stderr: Data
        /// stdout or stderr hit its cap and the script was stopped.
        public var truncated = false
        /// The exit status (0 = success; non-zero runs that printed something still return).
        public var exitStatus: Int32 = 0
    }

    public static let maxOutputBytes = 256 * 1024
    public static let maxErrorBytes = 64 * 1024

    public static func run(script: URL, arguments: [String] = [], workingDirectory: URL, environment: [String: String],
                           timeout: TimeInterval = 10) async throws -> Data {
        try await runCapturing(script: script, arguments: arguments, workingDirectory: workingDirectory, environment: environment, timeout: timeout).stdout
    }

    public static func runCapturing(script: URL, arguments: [String] = [], workingDirectory: URL, environment: [String: String],
                                    timeout: TimeInterval = 10, maxOutputBytes: Int = ScriptRunner.maxOutputBytes,
                                    maxErrorBytes: Int = ScriptRunner.maxErrorBytes) async throws -> Output {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Output, Error>) in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result {
                    try runSync(script: script, arguments: arguments, workingDirectory: workingDirectory, environment: environment,
                                timeout: timeout, maxOutputBytes: maxOutputBytes, maxErrorBytes: maxErrorBytes)
                })
            }
        }
    }

    /// Blocking variant (for command-line tools); the app uses the async one.
    public static func runSync(script: URL, arguments: [String] = [], workingDirectory: URL, environment: [String: String],
                               timeout: TimeInterval = 10, maxOutputBytes: Int = ScriptRunner.maxOutputBytes,
                               maxErrorBytes: Int = ScriptRunner.maxErrorBytes) throws -> Output {
        let process = Process()
        if FileManager.default.isExecutableFile(atPath: script.path) {
            process.executableURL = script
            process.arguments = arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [script.path] + arguments
        }
        process.currentDirectoryURL = workingDirectory
        process.environment = environment
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        let group = ProcessGroupKiller()
        // When the script itself exits, kill whatever it left running in its group
        // (they would otherwise hold stdout open and outlive Harbor's interest).
        process.terminationHandler = { _ in group.leaderExited() }

        do { try process.run() } catch {
            throw Failure.launch(error.localizedDescription)
        }
        group.adopt(process.processIdentifier)
        if !process.isRunning { group.leaderExited() }

        // Boxes: these values are written from other queues (Dispatch
        // closures are @Sendable, so captured vars can't be mutated).
        let timedOut = LockedValue(false)
        let killer = DispatchWorkItem {
            guard process.isRunning || group.isKnown else { return }
            timedOut.set(true)
            group.signal(SIGTERM)
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { group.signal(SIGKILL) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

        let errResult = LockedValue((Data(), false))
        let drained = DispatchGroup()
        drained.enter()
        DispatchQueue.global(qos: .utility).async {
            errResult.set(drain(err.fileHandleForReading, cap: maxErrorBytes) { group.signal(SIGKILL) })
            drained.leave()
        }
        let (outData, outTruncated) = drain(out.fileHandleForReading, cap: maxOutputBytes) { group.signal(SIGKILL) }
        process.waitUntilExit()
        drained.wait()
        killer.cancel()
        let (errData, errTruncated) = errResult.value

        if timedOut.value && !(outTruncated || errTruncated) {
            throw Failure.timedOut(timeout)
        } else if process.terminationStatus != 0 && outData.isEmpty {
            throw Failure.exit(process.terminationStatus, String(decoding: errData.prefix(4096), as: UTF8.self))
        }
        return Output(stdout: outData, stderr: errData, truncated: outTruncated || errTruncated, exitStatus: process.terminationStatus)
    }

    /// Reads until EOF, keeping at most `cap` bytes; calls `overflow` once when the
    /// cap is passed and keeps reading (discarding) so the writer is never blocked.
    static func drain(_ handle: FileHandle, cap: Int, overflow: () -> Void) -> (Data, Bool) {
        var data = Data()
        var truncated = false
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            guard !truncated else { continue }
            if data.count + chunk.count > cap {
                data.append(chunk.prefix(cap - data.count))
                truncated = true
                overflow()
            } else {
                data.append(chunk)
            }
        }
        return (data, truncated)
    }
}

/// Signals a script's process group (or just the script, if it isn't a group
/// leader — never Harbor's own group).
final class ProcessGroupKiller: @unchecked Sendable {
    private let lock = NSLock()
    private var pid: pid_t = 0
    private var ownGroup = false
    private var exited = false

    var isKnown: Bool { lock.lock(); defer { lock.unlock() }; return pid > 0 }

    func adopt(_ pid: pid_t) {
        let pgid = getpgid(pid)
        lock.lock()
        self.pid = pid
        ownGroup = pgid == pid && pgid != getpgrp()
        lock.unlock()
    }

    /// The script exited: kill what it left behind in its group.
    func leaderExited() {
        lock.lock(); exited = true; lock.unlock()
        signal(SIGKILL)
    }

    func signal(_ sig: Int32) {
        lock.lock(); let pid = pid, ownGroup = ownGroup, exited = exited; lock.unlock()
        guard pid > 0 else { return }
        // A group id stays reserved while any member lives, so killpg is safe after the
        // leader exits; a bare pid may be reused once reaped, so it is only signalled before.
        if ownGroup { _ = killpg(pid, sig) } else if !exited { _ = kill(pid, sig) }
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
