import AppKit
import OrbitalCore

/// Everything about this launch, read from our own bundle: identity (used to
/// avoid a second instance and to place Application Support/Logs) and the
/// declared `Orbital*` launch configuration (used to build and address the
/// server). Both come from the same bundle, are validated the same way, and
/// have exactly one consumer — AppDelegate — so there's no real split to make
/// between them. `init() throws` reads and validates everything once, before
/// any side effect; `bundleID` never leaves this type, since its only two
/// uses ("is another instance already running," "where does Application
/// Support go") are answered here as behavior instead.
struct App {
    private let bundleID: String

    let name: String

    let resourcesDirectory: URL
    let supportDirectory: URL
    let logFile: URL

    let executableName: String
    let executableArguments: [String]
    let executableArgumentsExpanded: [String]
    let port: UInt16
    let openPath: String
    let openURL: URL
    let healthPath: String
    let healthURL: URL
    let healthTimeout: TimeInterval
    let shutdownTimeout: TimeInterval
    let seeds: [String]

    let watchdogExecutable: URL

    /// The bundle itself isn't shaped right: a file a real .app bundle
    /// always has is missing, regardless of what Info.plist says. Every run
    /// mode — a release bundle, or the debug bundle make-dev-app.sh
    /// assembles — is a real .app bundle, so this only throws in the
    /// unexpected case (e.g. someone execs the raw .build binary directly,
    /// or the packaging script failed to place OrbitalWatchdog alongside us).
    struct BundleError: LocalizedError {
        let missing: String
        var errorDescription: String? {
            "The bundle is missing \(missing). (Did you run from a .app bundle?)"
        }
    }

    /// The bundle is real, but a required key is missing from its
    /// Info.plist.
    struct InfoError: LocalizedError {
        let missing: String
        var errorDescription: String? {
            "Info.plist is missing \(missing)."
        }
    }

    /// A required key is present, but its value isn't a valid path.
    struct InfoPathError: LocalizedError {
        let key: String
        var errorDescription: String? {
            "Info.plist's \(key) isn't a valid path."
        }
    }

    init() throws {
        // Order follows what's needed when, not which error type is thrown:
        // identity and declared Orbital* config straight from Info.plist
        // first, then filesystem locations derived from that identity, then
        // the one other bundle fact (the watchdog helper) still needed.
        guard let info = Bundle.main.infoDictionary else {
            throw BundleError(missing: "Info.plist")
        }
        guard let bundleID = info["CFBundleIdentifier"] as? String else {
            throw InfoError(missing: "CFBundleIdentifier")
        }
        guard let name = info["CFBundleName"] as? String else {
            throw InfoError(missing: "CFBundleName")
        }
        guard let executableName = info["OrbitalExecutable"] as? String else {
            throw InfoError(missing: "OrbitalExecutable")
        }
        guard let executableArguments = info["OrbitalExecutableArguments"] as? [String] else {
            throw InfoError(missing: "OrbitalExecutableArguments")
        }
        guard let port = (info["OrbitalPort"] as? NSNumber)?.uint16Value, port > 0 else {
            throw InfoError(missing: "OrbitalPort")
        }
        let openPath = (info["OrbitalOpenPath"] as? String) ?? "/"
        let healthPath = (info["OrbitalHealthPath"] as? String) ?? "/"
        let base = URL(string: "http://127.0.0.1:\(port)")!
        guard let openURL = URL(string: openPath, relativeTo: base) else {
            throw InfoPathError(key: "OrbitalOpenPath")
        }
        guard let healthURL = URL(string: healthPath, relativeTo: base) else {
            throw InfoPathError(key: "OrbitalHealthPath")
        }

        guard let resourcesDirectory = Bundle.main.resourceURL else {
            throw BundleError(missing: "Contents/Resources")
        }
        // Keyed by bundle ID — stable across app renames.
        let supportDirectory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(bundleID)
        // Keyed by app name — the macOS convention, and human-readable.
        let logFile = FileManager.default
            .urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs")
            .appendingPathComponent(name)
            .appendingPathComponent("server.log")

        guard let watchdogExecutable = Bundle.main.url(forAuxiliaryExecutable: "OrbitalWatchdog") else {
            throw BundleError(missing: "OrbitalWatchdog")
        }

        self.bundleID = bundleID

        self.name = name

        self.resourcesDirectory = resourcesDirectory
        self.supportDirectory = supportDirectory
        self.logFile = logFile

        self.executableName = executableName
        self.executableArguments = executableArguments
        self.executableArgumentsExpanded = executableArguments.map {
            $0.replacingOccurrences(of: "${APPLICATION_RESOURCES}", with: resourcesDirectory.path)
                .replacingOccurrences(of: "${APPLICATION_SUPPORT}", with: supportDirectory.path)
                .replacingOccurrences(of: "${PORT}", with: String(port))
        }
        self.port = port
        self.openPath = openPath
        self.openURL = openURL
        self.healthPath = healthPath
        self.healthURL = healthURL
        self.healthTimeout = (info["OrbitalHealthTimeout"] as? NSNumber)?.doubleValue ?? 10
        self.shutdownTimeout = (info["OrbitalShutdownTimeout"] as? NSNumber)?.doubleValue ?? 5
        self.seeds = (info["OrbitalSeedFromApplicationResources"] as? [String]) ?? []

        self.watchdogExecutable = watchdogExecutable
    }

    /// Another running instance with the same bundle ID, if any — macOS's own
    /// process registry is the source of truth, no IPC or lock file needed.
    func alreadyRunningInstance() -> NSRunningApplication? {
        let myPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .first(where: { $0.processIdentifier != myPID })
    }
}
