import Foundation
import Darwin
import HarborCore

/// A minimal Unix-domain stream socket server that delivers newline-delimited
/// payloads. Only processes of the same user can connect: the socket file is
/// created with mode 0600 inside the user's Application Support folder.
final class UnixSocketServer {
    enum Failure: LocalizedError {
        case pathTooLong(String)
        case system(String, Int32)
        var errorDescription: String? {
            switch self {
            case .pathTooLong(let p): return "Socket path is too long: \(p)"
            case .system(let call, let code): return "\(call) failed: \(String(cString: strerror(code)))"
            }
        }
    }

    let path: String
    /// Called on a background queue with each complete line.
    var onLine: ((Data) -> Void)?
    /// Maximum bytes accepted per connection.
    var maxConnectionBytes = 1 << 20

    private let acceptQueue = DispatchQueue(label: "app.harbor.claude.accept")
    private let clientQueue = DispatchQueue(label: "app.harbor.claude.client", attributes: .concurrent)
    private var source: DispatchSourceRead?

    init(path: String) { self.path = path }
    deinit { stop() }

    func start() throws {
        guard source == nil else { return }
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        unlink(path)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.system("socket", errno) }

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
        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, length) }
        }
        guard bound == 0 else { let e = errno; close(fd); throw Failure.system("bind", e) }
        chmod(path, 0o600)
        guard listen(fd, 16) == 0 else { let e = errno; close(fd); unlink(path); throw Failure.system("listen", e) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: acceptQueue)
        src.setEventHandler { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { break }
                self?.handle(client)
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

    private func handle(_ client: Int32) {
        // Accepted sockets inherit O_NONBLOCK on BSD; read them blocking with a timeout.
        _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSigPipe: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        clientQueue.async { [weak self] in
            defer { close(client) }
            var buffer = Data()
            var chunk = [UInt8](repeating: 0, count: 16 * 1024)
            while true {
                let n = read(client, &chunk, chunk.count)
                if n <= 0 { break }
                buffer.append(contentsOf: chunk[0..<n])
                guard let self else { return }
                if buffer.count > self.maxConnectionBytes { return }
            }
            guard let self else { return }
            // Hooks usually send one object without a trailing newline.
            if !buffer.isEmpty && buffer.last != 0x0A { buffer.append(0x0A) }
            let (lines, _) = ClaudeHookEvent.splitLines(buffer)
            lines.forEach { self.onLine?($0) }
        }
    }
}
