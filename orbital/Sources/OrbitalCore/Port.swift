import Foundation

/// True if nothing answers a loopback client at host:port — i.e. it could be
/// claimed.
///
/// Probes by `connect()`, not `bind()`: a specific-address bind can coexist
/// with a foreign wildcard (`0.0.0.0`) listener under `SO_REUSEADDR`, and
/// without it a wildcard bind on our own end would false-positive against a
/// listener on some other, unrelated interface. `connect()` instead asks the
/// exact question Orbital cares about — does anything answer a loopback
/// client on this port — which is also what the health check and web view
/// will do moments later. `ECONNREFUSED` means free; a successful connect
/// means taken.
///
/// The connect is non-blocking with a short bounded wait, not a plain
/// blocking `connect()`: a socket that's been `bind()`'d but never
/// `listen()`'d on doesn't refuse a SYN, it silently drops it, so a blocking
/// connect to one retries via normal TCP retransmission and can take tens of
/// seconds to fail — long enough to freeze the app on launch. A live listener
/// or a genuinely closed port both resolve in microseconds on loopback, so
/// the bound only ever bites the pathological case; when it's hit, we can't
/// prove the port free, so we report it taken (the same benign failure mode
/// as a real conflict, rather than risking a launch onto a port something
/// still holds).
///
/// Inherently racy regardless: the port can be claimed again before the
/// caller acts on the answer (TOCTOU). The window is tiny and the failure
/// mode benign — the server fails to bind and the unexpected-exit dialog
/// points at the log.
package func isPortFree(host: String = "127.0.0.1", port: UInt16, timeout: TimeInterval = 0.3) -> Bool {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return false }
    defer { close(fd) }

    let flags = fcntl(fd, F_GETFL, 0)
    guard flags != -1, fcntl(fd, F_SETFL, flags | O_NONBLOCK) != -1 else { return false }

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = inet_addr(host)

    let connectResult = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    if connectResult == 0 { return false }
    guard errno == EINPROGRESS else { return errno == ECONNREFUSED }

    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
    guard poll(&pfd, 1, Int32(timeout * 1000)) > 0 else { return false }

    var socketError: Int32 = 0
    var len = socklen_t(MemoryLayout<Int32>.size)
    getsockopt(fd, SOL_SOCKET, SO_ERROR, &socketError, &len)
    return socketError == ECONNREFUSED
}
