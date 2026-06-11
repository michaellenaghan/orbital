import XCTest
import Foundation
@testable import OrbitalCore

final class ClientTests: XCTestCase {
    // MARK: Readiness

    /// With nothing listening on the port, the probe never succeeds and
    /// waitUntilReady reports failure after the timeout.
    func testWaitUntilReadyTimesOut() {
        // A port nothing is expected to be serving during the test run.
        let client = Client(healthURL: URL(string: "http://127.0.0.1:59999/")!, healthTimeout: 0.3)

        let done = XCTestExpectation(description: "readiness times out")
        var timedOut = false
        client.waitUntilReady { ready in
            timedOut = !ready
            done.fulfill()
        }

        wait(for: [done], timeout: 5)
        XCTAssertTrue(timedOut)
    }
}
