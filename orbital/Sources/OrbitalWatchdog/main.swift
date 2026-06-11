import Foundation

// OrbitalWatchdog: keeps the executable's lifetime tied to the app's.
//
//   OrbitalWatchdog <shutdownTimeout> <executable> [executableArgument, ...]
//
// The app (Orbital) spawns this helper holding the write end of a pipe
// connected to our stdin, then spawns nothing else itself. We start the real
// executable and watch our stdin: when the app exits for any reason — clean quit
// or crash — the OS closes the pipe, we see EOF, and we shut the executable down
// (SIGTERM, then SIGKILL after the grace the app gave us). This gives orphan
// protection without modifying the executable binary. Note we watch the *parent*
// and reap the *executable*; the app owns the timing and passes it in.

func fail(_ message: String, status: Int32) -> Never {
    FileHandle.standardError.write(Data("OrbitalWatchdog: \(message)\n".utf8))
    exit(status)
}

func parseArguments(_ arguments: [String]) -> (
    shutdownTimeout: TimeInterval, executable: String, executableArguments: [String]
) {
    guard arguments.count >= 3 else {
        fail(
            "invalid arguments: expected <shutdownTimeout> <executable> [executableArgument, ...]",
            status: 64)
    }
    guard let shutdownTimeout = TimeInterval(arguments[1]) else {
        fail("invalid argument: shutdown timeout: \(arguments[1])", status: 64)
    }
    return (shutdownTimeout, arguments[2], Array(arguments.dropFirst(3)))
}

let (shutdownTimeout, executable, executableArguments) = parseArguments(CommandLine.arguments)

let process = Process()
process.executableURL = URL(fileURLWithPath: executable)
process.arguments = executableArguments
process.standardInput = FileHandle.nullDevice
// stdout/stderr are inherited; the app points ours at the log file.

do {
    try process.run()
} catch {
    fail("failed to start \(executable): \(error)", status: 66)
}

DispatchQueue.global().async {
    // availableData blocks until data arrives; empty data means EOF.
    while !FileHandle.standardInput.availableData.isEmpty {}
    process.terminate() // SIGTERM; PocketBase et al. shut down cleanly
    DispatchQueue.global().asyncAfter(deadline: .now() + shutdownTimeout) {
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
        }
    }
}

process.waitUntilExit()

exit(process.terminationStatus)
