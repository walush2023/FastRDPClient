import Darwin
import Foundation

/// The UDP half of `LocalRelay`, on plain BSD sockets.
///
/// RDP's UDP transport carries the video stream: thousands of small datagrams a second. Network.framework
/// hands those over one per callback, which cost about 40% of a CPU core at 4,000 packets/s. Here each
/// wake-up drains every waiting datagram in a tight loop with a reused buffer, about a tenth of that.
///
/// FreeRDP may open more than one UDP socket (reliable and lossy channels), so each client address gets
/// its own connected socket to the real host.
final class UDPRelay: @unchecked Sendable {
    private let queue: DispatchQueue
    private let listenFD: Int32
    private let listenSource: DispatchSourceRead
    private let remote: (addr: sockaddr_storage, len: socklen_t)
    private var flows: [Data: Flow] = [:]
    private var buffer = [UInt8](repeating: 0, count: 65536)

    private final class Flow {
        let fd: Int32
        let client: sockaddr_storage
        let clientLen: socklen_t
        var source: DispatchSourceRead?
        init(fd: Int32, client: sockaddr_storage, clientLen: socklen_t) {
            self.fd = fd; self.client = client; self.clientLen = clientLen
        }
    }

    init(localPort: UInt16, remoteHost: String, remotePort: UInt16, queue: DispatchQueue) throws {
        self.queue = queue
        remote = try Self.resolve(remoteHost, port: remotePort)

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = localPort.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0 else {
            let err = errno
            close(fd)
            throw POSIXError(.init(rawValue: err) ?? .EADDRINUSE)
        }
        Self.prepare(fd)
        listenFD = fd
        listenSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        listenSource.setEventHandler { [weak self] in self?.drainListener() }
        listenSource.setCancelHandler { close(fd) }
        listenSource.resume()
    }

    func stop() {
        queue.async { [self] in
            listenSource.cancel()
            flows.values.forEach { $0.source?.cancel() }
            flows.removeAll()
        }
    }

    // MARK: Forwarding

    /// FreeRDP → real host.
    private func drainListener() {
        var from = sockaddr_storage()
        for _ in 0..<Self.batch {
            var fromLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let n = buffer.withUnsafeMutableBytes { buf in
                withUnsafeMutablePointer(to: &from) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(listenFD, buf.baseAddress, buf.count, 0, $0, &fromLen)
                    }
                }
            }
            guard n > 0 else { return }   // EAGAIN: drained
            let key = withUnsafeBytes(of: &from) { Data($0.prefix(Int(fromLen))) }
            guard let flow = flows[key] ?? openFlow(client: from, clientLen: fromLen, key: key) else { continue }
            _ = buffer.withUnsafeBytes { send(flow.fd, $0.baseAddress, n, 0) }
        }
    }

    /// Real host → FreeRDP.
    private func drain(_ flow: Flow) {
        var client = flow.client
        for _ in 0..<Self.batch {
            let n = buffer.withUnsafeMutableBytes { recv(flow.fd, $0.baseAddress, $0.count, 0) }
            guard n > 0 else { return }
            _ = buffer.withUnsafeBytes { buf in
                withUnsafePointer(to: &client) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(listenFD, buf.baseAddress, n, 0, $0, flow.clientLen)
                    }
                }
            }
        }
    }

    private func openFlow(client: sockaddr_storage, clientLen: socklen_t, key: Data) -> Flow? {
        var remote = remote
        let fd = socket(Int32(remote.addr.ss_family), SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        let ok = withUnsafePointer(to: &remote.addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, remote.len) }
        }
        guard ok == 0 else { close(fd); return nil }
        Self.prepare(fd)
        let flow = Flow(fd: fd, client: client, clientLen: clientLen)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self, unowned flow] in self?.drain(flow) }
        source.setCancelHandler { close(fd) }
        source.resume()
        flow.source = source
        flows[key] = flow
        return flow
    }

    // MARK: Helpers

    /// Datagrams handled per wake-up before letting the other direction run; the source fires again
    /// right away if more are waiting.
    private static let batch = 512

    private static func prepare(_ fd: Int32) {
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var size: Int32 = 4 << 20   // room for a burst of video frames
        setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func resolve(_ host: String, port: UInt16) throws -> (addr: sockaddr_storage, len: socklen_t) {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_DGRAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &result) == 0, let first = result else {
            throw POSIXError(.EHOSTUNREACH)
        }
        defer { freeaddrinfo(result) }
        // Prefer IPv4, like the TCP side usually ends up using on a LAN.
        var pick = first
        var p: UnsafeMutablePointer<addrinfo>? = first
        while let cur = p {
            if cur.pointee.ai_family == AF_INET { pick = cur; break }
            p = cur.pointee.ai_next
        }
        var storage = sockaddr_storage()
        let len = pick.pointee.ai_addrlen
        withUnsafeMutableBytes(of: &storage) { dst in
            dst.copyMemory(from: UnsafeRawBufferPointer(start: pick.pointee.ai_addr, count: Int(len)))
        }
        return (storage, len)
    }
}
