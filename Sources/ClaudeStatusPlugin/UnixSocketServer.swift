import Foundation
import Darwin
import HarborCore

/// A minimal Unix-domain stream socket server that delivers newline-delimited
/// payloads (one Claude Code hook event per connection).
///
/// Hardening (see Docs/notes/extensions.md, "Security review"):
/// - The socket is created with mode 0600 atomically (umask 077 around `bind`), in a
///   directory that must belong to the user and not be writable by others.
/// - An existing file at the path is replaced only if it is a socket.
/// - Every connection's peer must run as the same user (`getpeereid`).
/// - At most `LocalSocketLimits.maxConcurrentConnections` connections are served at
///   once; each may send `maxConnectionBytes` within `connectionDeadline` seconds.
/// - Events are rate-limited (`LocalSocketLimits.eventsPerSecond`, burst 100); extra
///   events are dropped. Malformed JSON is dropped by the consumer.
final class UnixSocketServer {
    enum Failure: LocalizedError {
        case pathTooLong(String)
        case unsafeDirectory(String)
        case notASocket(String)
        case system(String, Int32)
        var errorDescription: String? {
            switch self {
            case .pathTooLong(let p): return "Socket path is too long: \(p)"
            case .unsafeDirectory(let p): return "The socket folder \(p) is writable by other users or not yours"
            case .notASocket(let p): return "\(p) exists and isn't a socket; not replacing it"
            case .system(let call, let code): return "\(call) failed: \(String(cString: strerror(code)))"
            }
        }
    }

    let path: String
    /// Called on a background queue with each complete line.
    var onLine: ((Data) -> Void)?
    /// Maximum bytes accepted per connection.
    var maxConnectionBytes = LocalSocketLimits.maxConnectionBytes

    private let acceptQueue = DispatchQueue(label: "app.harbor.claude.accept")
    private let clientQueue = DispatchQueue(label: "app.harbor.claude.client", attributes: .concurrent)
    private var source: DispatchSourceRead?
    private let lock = NSLock()
    private var openConnections = 0
    private var budget = TokenBucket(capacity: 100, perSecond: LocalSocketLimits.eventsPerSecond)

    init(path: String) { self.path = path }
    deinit { stop() }

    func start() throws {
        guard source == nil else { return }
        let directory = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try Self.checkDirectory(directory)
        if let type = (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType {
            guard type == .typeSocket else { throw Failure.notASocket(path) }
            unlink(path)
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.system("socket", errno) }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)   // never inherited by scripts Harbor runs

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8) + [0]
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= capacity else { close(fd); throw Failure.pathTooLong(path) }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        // The socket file gets its mode from the umask at bind time: 077 → 0600, with no
        // window in which another user could connect (chmod after bind would leave one).
        let oldMask = umask(0o077)
        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, length) }
        }
        let bindErrno = errno
        umask(oldMask)
        guard bound == 0 else { close(fd); throw Failure.system("bind", bindErrno) }
        chmod(path, 0o600)
        guard listen(fd, 16) == 0 else { let e = errno; close(fd); unlink(path); throw Failure.system("listen", e) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: acceptQueue)
        src.setEventHandler { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { break }
                if let self { self.handle(client) } else { close(client) }
            }
        }
        let socketPath = path
        src.setCancelHandler {
            close(fd)
            unlink(socketPath)
        }
        src.resume()
        source = src
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    /// The folder must be the user's and not writable by group or others, or another
    /// user could swap the socket for their own.
    static func checkDirectory(_ directory: String) throws {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: directory),
              let owner = (attrs[.ownerAccountID] as? NSNumber)?.uint32Value,
              let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue else { throw Failure.unsafeDirectory(directory) }
        guard owner == geteuid(), mode & 0o022 == 0 else { throw Failure.unsafeDirectory(directory) }
    }

    private func acquireSlot() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard openConnections < LocalSocketLimits.maxConcurrentConnections else { return false }
        openConnections += 1
        return true
    }

    private func releaseSlot() { lock.lock(); openConnections -= 1; lock.unlock() }

    private func takeEventToken() -> Bool { lock.lock(); defer { lock.unlock() }; return budget.take() }

    private func handle(_ client: Int32) {
        _ = fcntl(client, F_SETFD, FD_CLOEXEC)
        // Same user only (the 0600 mode already says so; this also covers a socket
        // reached through a different path or a mode changed behind Harbor's back).
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == geteuid() else { close(client); return }
        guard acquireSlot() else { close(client); return }   // flood: drop, don't queue

        // Accepted sockets inherit O_NONBLOCK on BSD; read them blocking with a timeout.
        _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSigPipe: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        let limit = maxConnectionBytes
        clientQueue.async { [weak self] in
            defer { close(client); self?.releaseSlot() }
            let deadline = Date().addingTimeInterval(LocalSocketLimits.connectionDeadline)
            var buffer = Data()
            var chunk = [UInt8](repeating: 0, count: 16 * 1024)
            while Date() < deadline {
                let n = read(client, &chunk, chunk.count)
                if n <= 0 { break }
                buffer.append(contentsOf: chunk[0..<n])
                if buffer.count > limit { return }   // oversized: drop the whole payload
            }
            guard let self else { return }
            // Hooks usually send one object without a trailing newline.
            if !buffer.isEmpty && buffer.last != 0x0A { buffer.append(0x0A) }
            let (lines, _) = ClaudeHookEvent.splitLines(buffer)
            for line in lines.prefix(16) where self.takeEventToken() { self.onLine?(line) }
        }
    }
}
