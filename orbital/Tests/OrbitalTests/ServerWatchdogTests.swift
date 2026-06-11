import XCTest
import Foundation
@testable import OrbitalCore

final class ServerWatchdogTests: XCTestCase {
    var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    // MARK: Helpers

    private func watchdogURL() throws -> URL {
        let dir = URL(fileURLWithPath: Bundle(for: Self.self).bundlePath).deletingLastPathComponent()
        let url = dir.appendingPathComponent("OrbitalWatchdog")
        XCTAssert(FileManager.default.fileExists(atPath: url.path), "\(url.path) not found")
        return url
    }

    private func makeWatchdog(
        executable: URL,
        arguments: [String] = [],
        shutdownTimeout: TimeInterval = 1
    ) throws -> ServerWatchdog {
        ServerWatchdog(
            watchdogExecutable: try watchdogURL(),
            serverExecutable: executable,
                    serverExecutableArguments: arguments,
            serverLogFile: tmpDir.appendingPathComponent("logs/server.log"),
            serverShutdownTimeout: shutdownTimeout
        )
    }

    // MARK: Tests

    /// When the server process exits unexpectedly, onUnexpectedExit fires with
    /// its exit status.
    func testOnUnexpectedExitFiresWhenServerCrashes() throws {
        let watchdog = try makeWatchdog(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "exit 1"]
        )
        let done = XCTestExpectation(description: "onUnexpectedExit fires")
        var capturedStatus: Int32?
        watchdog.onUnexpectedExit = { status in
            capturedStatus = status
            done.fulfill()
        }
        try watchdog.start()

        wait(for: [done], timeout: 5)
        XCTAssertNotNil(capturedStatus)
    }

    /// A running server stops cleanly when asked — stop() returns well
    /// before the sleep would have ended, so the server was terminated, not
    /// waited out.
    func testStartThenStop() throws {
        let watchdog = try makeWatchdog(
            executable: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["30"]
        )
        try watchdog.start()

        let started = Date()
        watchdog.stop()
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    /// start() creates the log file (and its directory) when missing — the
    /// watchdog owns the log end-to-end.
    func testStartCreatesLogFile() throws {
        let watchdog = try makeWatchdog(
            executable: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["30"]
        )
        try watchdog.start()

        let logFile = tmpDir.appendingPathComponent("logs/server.log")
        XCTAssertTrue(FileManager.default.fileExists(atPath: logFile.path))

        watchdog.stop()
    }

    /// logSinceStart() returns exactly what this run wrote — found via the
    /// marker start() writes, not a blind tail of the whole file.
    func testLogSinceStartCapturesThisRunsOutput() throws {
        let watchdog = try makeWatchdog(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "echo hello; exit 1"]
        )
        let done = XCTestExpectation(description: "onUnexpectedExit fires")
        watchdog.onUnexpectedExit = { _ in done.fulfill() }
        try watchdog.start()

        wait(for: [done], timeout: 5)
        XCTAssertEqual(watchdog.logSinceStart(), "hello")
    }

    /// With nothing written since start(), logSinceStart() is empty — not a
    /// tail of unrelated content from a previous run.
    func testLogSinceStartIsEmptyWhenNothingWasWritten() throws {
        let watchdog = try makeWatchdog(
            executable: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["30"]
        )
        try watchdog.start()

        XCTAssertEqual(watchdog.logSinceStart(), "")

        watchdog.stop()
    }
}
