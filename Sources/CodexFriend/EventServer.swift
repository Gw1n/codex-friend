import Foundation

/// Принимает один JSON-пакет на соединение в приватном Unix-сокете.
final class EventServer {
    typealias Handler = (_ event: [String: Any], _ reply: @escaping (Data) -> Void) -> Void
    private static let maxRequest = 2 * 1024 * 1024

    private let lockFD: Int32
    private let source: DispatchSourceRead
    private let workers = DispatchQueue(label: "codexfriend.events", attributes: .concurrent)
    private let onRequest: Handler

    init(onRequest: @escaping Handler) throws {
        let directory = "/tmp/codex-friend-\(getuid())"
        guard mkdir(directory, 0o700) == 0 || errno == EEXIST else {
            throw POSIXError(.EACCES)
        }
        var info = stat()
        guard lstat(directory, &info) == 0, info.st_uid == getuid(),
              info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0 else {
            throw POSIXError(.EACCES)
        }

        let lock = open(directory + "/lock", O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw POSIXError(.EACCES) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            close(lock)
            throw POSIXError(.EADDRINUSE)
        }

        let fd: Int32
        do {
            fd = try Self.listen(at: directory + "/events.sock")
        } catch {
            close(lock)
            throw error
        }

        lockFD = lock
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "codexfriend.accept"))
        source.setCancelHandler { close(fd) }
        self.onRequest = onRequest
    }

    deinit {
        source.cancel()
        close(lockFD)
    }

    private static func listen(at path: String) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        unlink(path)
        var address = sockaddr_un()
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8CString.map(UInt8.init(bitPattern:))) }

        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, Darwin.listen(fd, 16) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            close(fd)
            throw POSIXError(code)
        }
        return fd
    }

    func start() {
        let fd = Int32(source.handle)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            while true {
                let client = accept(fd, nil, nil)
                guard client >= 0 else { return }
                self.workers.async { self.receive(client) }
            }
        }
        source.activate()
    }

    private func receive(_ fd: Int32) {
        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        var noSignal: Int32 = 1
        guard fcntl(fd, F_SETFL, 0) == 0,
              setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, size) == 0,
              setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, size) == 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            close(fd)
            return
        }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let length = recv(fd, &buffer, buffer.count, 0)
            if length == 0 { break }
            if length < 0 && errno == EINTR { continue }
            guard length > 0, data.count + length <= Self.maxRequest else {
                close(fd)
                return
            }
            data.append(contentsOf: buffer.prefix(length))
        }
        guard let event = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            close(fd)
            return
        }
        DispatchQueue.main.async {
            self.onRequest(event) { body in
                self.workers.async {
                    defer { close(fd) }
                    body.withUnsafeBytes { bytes in
                        guard let base = bytes.baseAddress else { return }
                        var offset = 0
                        while offset < bytes.count {
                            let sent = send(fd, base + offset, bytes.count - offset, 0)
                            if sent < 0 && errno == EINTR { continue }
                            guard sent > 0 else { return }
                            offset += sent
                        }
                    }
                }
            }
        }
    }
}
