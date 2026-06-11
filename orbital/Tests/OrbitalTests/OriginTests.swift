import XCTest
import Foundation
@testable import OrbitalCore

final class OriginTests: XCTestCase {
    func testSameOriginMatchesHostAndPort() {
        let origin = Origin(port: 9876, openURL: URL(string: "http://127.0.0.1:9876/")!)
        XCTAssertTrue(origin.isSameOrigin(URL(string: "http://127.0.0.1:9876/some/path")!))
        XCTAssertFalse(origin.isSameOrigin(URL(string: "http://127.0.0.1:9999/")!))
        // localhost is a different browser origin even though it reaches the same server.
        XCTAssertFalse(origin.isSameOrigin(URL(string: "http://localhost:9876/")!))
        // https to the same host:port is still a different origin.
        XCTAssertFalse(origin.isSameOrigin(URL(string: "https://127.0.0.1:9876/")!))
    }

    func testURLsResolveAgainstOrigin() {
        let origin = Origin(port: 9876, openURL: URL(string: "http://127.0.0.1:9876/app")!)
        XCTAssertEqual(origin.openURL.absoluteString, "http://127.0.0.1:9876/app")
    }
}
