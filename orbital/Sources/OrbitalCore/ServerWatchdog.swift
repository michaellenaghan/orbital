import Foundation

/// Ties the server's lifetime to the app's — by managing a watchdog, not the
/// server itself. It never spawns the server directly: it spawns the
/// OrbitalWatchdog helper, holding the write end of a pipe to the watchdog's
/// stdin. The watchdog runs the real server and reaps it when the pipe closes
/// — which the OS guarantees even if this app crashes. (See
/// Sources/OrbitalWatchdog.) The process this type manages — spawns, tracks,
/// signals, waits on — is always the watchdog; the server executable is only
/// ever passed to it as an argument.
///
/// The server's current working directory is a disposable, always-empty
/// directory under system temp — never Application Support or the bundle.
/// A server must never rely on relative paths or its own cwd; every path it
/// needs arrives via `${APPLICATION_SUPPORT}`/`${APPLICATION_RESOURCES}`
/// arguments instead.
package final class ServerWatchdog {
    private let watchdog = Process()
    private let stdinPipe = Pipe()
    private let logFile: URL
    private var stopping = false
    private var startMarker: String?

    /// How long the app waits, after closing the watchdog's stdin, before
    /// SIGKILLing the watchdog itself — the grace the watchdog gives the server
    /// plus a margin, so the server is already gone by the time we force-kill
    /// its parent.
    private let watchdogShutdownTimeout: TimeInterval

    /// Called on the main thread if the server exits without `stop()` being
    /// called (the watchdog exits when the server does).
    package var onUnexpectedExit: ((Int32) -> Void)?

    package init(
        watchdogExecutable: URL,
        serverExecutable: URL,
        serverExecutableArguments: [String],
        serverLogFile: URL,
        serverShutdownTimeout: TimeInterval
    ) {
        self.logFile = serverLogFile
        watchdogShutdownTimeout = serverShutdownTimeout + 2

        watchdog.executableURL = watchdogExecutable
        watchdog.arguments =
            [String(serverShutdownTimeout), serverExecutable.path] + serverExecutableArguments
        watchdog.standardInput = stdinPipe
        watchdog.terminationHandler = { [weak self] proc in
            // Hop to the main thread via RunLoop, not DispatchQueue: this
            // handler fires on an arbitrary queue, and onUnexpectedExit's
            // caller shows a modal alert — a nested run loop, which won't
            // service the main dispatch queue while we're still inside an
            // active DispatchQueue.main.async callout. RunLoop.main.perform
            // isn't GCD-dispatched, so it doesn't have that problem.
            RunLoop.main.perform {
                guard let self, !self.stopping else { return }
                self.onUnexpectedExit?(proc.terminationStatus)
            }
        }
    }

    /// Creates the log file if needed and a fresh, empty working directory,
    /// writes a marker line so this run's output can be found again
    /// afterward, then launches the watchdog with its output appended to
    /// the log.
    package func start() throws {
        let fm = FileManager.default
        try fm.createDirectory(
            at: logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: logFile.path) {
            fm.createFile(atPath: logFile.path, contents: nil)
        }
        let logHandle = try FileHandle(forWritingTo: logFile)
        logHandle.seekToEndOfFile()

        let marker = "----- Start \(UUID().uuidString) @ \(Self.timestamp()) -----"
        startMarker = marker
        logHandle.write(Data((marker + "\n").utf8))

        watchdog.standardOutput = logHandle
        watchdog.standardError = logHandle

        let cwd = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: cwd, withIntermediateDirectories: true)
        watchdog.currentDirectoryURL = cwd

        try watchdog.run()
    }

    /// Everything logged since this run's start() — empty if nothing has
    /// been written (a clean run so far, or a failure before the server
    /// produced any output). Capped to the last 50 lines, in case a failing
    /// server floods the log before exiting.
    package func logSinceStart() -> String {
        guard let marker = startMarker,
              let content = try? String(contentsOf: logFile, encoding: .utf8),
              let markerRange = content.range(of: marker)
        else {
            return ""
        }
        let text = content[markerRange.upperBound...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.suffix(50).joined(separator: "\n")
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    /// Graceful shutdown: close the watchdog's stdin (it SIGTERMs the server,
    /// waits, then exits), with a SIGKILL backstop. Blocks the calling thread
    /// until the watchdog is gone — at most `watchdogShutdownTimeout`.
    ///
    /// Deliberately synchronous: an earlier async version delivered its
    /// completion via the main dispatch queue, which AppKit's
    /// `.terminateLater` wait loop doesn't reliably drain — the app hung on
    /// quit whenever termination was initiated from a run-loop callout.
    /// Blocking here lets `applicationShouldTerminate` return `.terminateNow`
    /// and skip that machinery entirely.
    package func stop() {
        stopping = true
        guard watchdog.isRunning else { return }
        try? stdinPipe.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(watchdogShutdownTimeout)
        while watchdog.isRunning && Date() < deadline {
            usleep(100_000)
        }
        if watchdog.isRunning {
            kill(watchdog.processIdentifier, SIGKILL)
        }
        // Written only once the process is confirmed dead, so there's no
        // concurrent writer to race with.
        if let handle = try? FileHandle(forWritingTo: logFile) {
            handle.seekToEndOfFile()
            handle.write(Data("----- Stop @ \(Self.timestamp()) -----\n".utf8))
            try? handle.close()
        }
    }
}
