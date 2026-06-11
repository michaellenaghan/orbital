import XCTest
import Foundation
@testable import OrbitalCore

final class SeedTests: XCTestCase {
    var tmpDir: URL!
    var srcDir: URL!
    var dstDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        srcDir = tmpDir.appendingPathComponent("resources")
        dstDir = tmpDir.appendingPathComponent("data")
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    // MARK: Helpers

    private func write(_ content: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    private func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: Tests

    func testNewFileIsCopied() throws {
        try write("hello", to: srcDir.appendingPathComponent("seed/new-file.txt"))

        try seed(srcDir: srcDir, dstDir: dstDir, seeds: ["seed"])

        let result = dstDir.appendingPathComponent("seed/new-file.txt")
        XCTAssertEqual(try read(result), "hello")
    }

    func testShippedFileIsOverwritten() throws {
        try write("v2", to: srcDir.appendingPathComponent("seed/shipped.txt"))
        try write("v1", to: dstDir.appendingPathComponent("seed/shipped.txt"))

        try seed(srcDir: srcDir, dstDir: dstDir, seeds: ["seed"])

        XCTAssertEqual(try read(dstDir.appendingPathComponent("seed/shipped.txt")), "v2")
    }

    func testServerWrittenFileIsUntouched() throws {
        try write("shipped", to: srcDir.appendingPathComponent("seed/shipped.txt"))
        try write("shipped", to: dstDir.appendingPathComponent("seed/shipped.txt"))
        try write("server data", to: dstDir.appendingPathComponent("seed/server-written.txt"))

        try seed(srcDir: srcDir, dstDir: dstDir, seeds: ["seed"])

        XCTAssertEqual(try read(dstDir.appendingPathComponent("seed/server-written.txt")), "server data")
    }

    func testCreatesDstDir() throws {
        try seed(srcDir: srcDir, dstDir: dstDir, seeds: [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dstDir.path))
    }
}
