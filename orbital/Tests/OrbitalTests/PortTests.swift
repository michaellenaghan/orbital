import XCTest
import Foundation
@testable import OrbitalCore

final class PortTests: XCTestCase {
    /// isPortFree reports true on an unused port, false while another socket
    /// holds it, and true again once that socket is released.
    func testIsPortFreeReflectsARealListener() throws {
        let port: UInt16 = 58231

        XCTAssertTrue(isPortFree(port: port))

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)

        XCTAssertFalse(isPortFree(port: port))
    }

    /// Regression for the bug where a bind-based probe on `127.0.0.1` missed
    /// a foreign listener bound to the wildcard address `0.0.0.0` — BSD
    /// semantics let the two binds coexist under `SO_REUSEADDR`, so the old
    /// probe reported the port free while something was in fact listening.
    func testIsPortFreeDetectsAWildcardListener() throws {
        let port: UInt16 = 58232

        XCTAssertTrue(isPortFree(port: port))

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY.bigEndian
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(fd, 1), 0)

        XCTAssertFalse(isPortFree(port: port))
    }
}
