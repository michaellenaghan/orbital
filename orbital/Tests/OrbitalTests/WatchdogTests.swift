import XCTest
import Foundation

final class WatchdogTests: XCTestCase {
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
        // The test bundle sits at .build/debug/OrbitalPackageTests.xctest;
        // OrbitalWatchdog is built to .build/debug/ alongside it.
        let bundleDir = URL(fileURLWithPath: Bundle(for: Self.self).bundlePath)
        let url = bundleDir.deletingLastPathComponent().appendingPathComponent("OrbitalWatchdog")
        XCTAssert(FileManager.default.fileExists(atPath: url.path), "\(url.path) not found")
        return url
    }

    private func sigtermIgnoringScript() throws -> URL {
        let script = tmpDir.appendingPathComponent("server.sh")
        try "#!/bin/sh\ntrap '' TERM\nsleep 60\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script
    }

    // MARK: Tests

    /// When the app exits (pipe closes), the watchdog kills the server.
    func testServerIsKilledWhenPipeClosed() throws {
        let pipe = Pipe()
        let watchdog = Process()
        watchdog.executableURL = try watchdogURL()
        watchdog.arguments = ["5", "/bin/sleep", "60"]
        watchdog.standardInput = pipe
        watchdog.standardOutput = FileHandle.nullDevice
        watchdog.standardError = FileHandle.nullDevice
        try watchdog.run()

        let done = XCTestExpectation(description: "watchdog exits after pipe closes")
        watchdog.terminationHandler = { _ in done.fulfill() }

        Thread.sleep(forTimeInterval: 0.2)
        try pipe.fileHandleForWriting.close()

        wait(for: [done], timeout: 5)
        XCTAssertFalse(watchdog.isRunning)
    }

    /// When the server ignores SIGTERM, the watchdog SIGKILLs it after the grace period.
    func testServerIsKilledAfterShutdownTimeout() throws {
        let pipe = Pipe()
        let watchdog = Process()
        watchdog.executableURL = try watchdogURL()
        watchdog.arguments = ["1", try sigtermIgnoringScript().path]
        watchdog.standardInput = pipe
        watchdog.standardOutput = FileHandle.nullDevice
        watchdog.standardError = FileHandle.nullDevice
        try watchdog.run()

        let done = XCTestExpectation(description: "watchdog SIGKILLs server after grace period")
        watchdog.terminationHandler = { _ in done.fulfill() }

        Thread.sleep(forTimeInterval: 0.2)
        try pipe.fileHandleForWriting.close()

        // The 5-second timeout gives the 1-second grace period generous headroom.
        wait(for: [done], timeout: 5)
        XCTAssertFalse(watchdog.isRunning)
    }
}
