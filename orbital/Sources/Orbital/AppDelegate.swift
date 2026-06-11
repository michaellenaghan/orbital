import AppKit
import OrbitalCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Retained only so shutdown can stop it; the environment and everything
    /// else built at launch is done being useful once the server is running.
    private var watchdog: ServerWatchdog?

    /// Latched by the first fatal alert. One failure often implies another —
    /// a crashed server also times out its health check — and each terminal
    /// callback fires independently; without the latch the second one stacks
    /// a fresh modal alert on top of the quit the first one already started.
    private var fatalAlertShown = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let app: App
        do {
            app = try App()
        } catch {
            // These are always programmer errors so we can title them "Orbital".
            fatalAlert("Orbital", error.localizedDescription)
            return
        }

        // A duplicate instance quits with no flash of UI.
        if let other = app.alreadyRunningInstance() {
            other.activate(options: [.activateAllWindows])
            NSApp.terminate(nil)
            return
        }

        let menu = makeMenu(appName: app.name)
        NSApp.mainMenu = menu.main
        NSApp.windowsMenu = menu.windows

        let viewController = ViewController(origin: Origin(port: app.port, openURL: app.openURL))
        let windowController = makeWindowController(
            contentViewController: viewController, title: app.name)
        // Constructing the window above forces the view controller's view to
        // load — showStatus needs that to have already happened, since
        // statusLabel is only set inside loadView().
        viewController.showStatus("Starting \(app.name)…")
        windowController.showWindow(nil)

        NSApp.activate(ignoringOtherApps: true)

        // Show this alert after we show the window; the window provides some
        // some context that the app is trying to open but can't.
        if !isPortFree(port: app.port) {
            fatalAlert(
                app.name,
                "Couldn't start: The port \(app.port) is already in use by another program. "
                    + "Please quit that program and try again.")
            return
        }

        let watchdog = ServerWatchdog(
            watchdogExecutable: app.watchdogExecutable,
            serverExecutable: app.resourcesDirectory.appendingPathComponent(app.executableName),
            serverExecutableArguments: app.executableArgumentsExpanded,
            serverLogFile: app.logFile,
            serverShutdownTimeout: app.shutdownTimeout)
        watchdog.onUnexpectedExit = { [weak self] status in
            guard let self else { return }
            fatalAlert(
                app.name,
                failureMessage(
                    "Unexpected exit: \(status)", watchdog: watchdog, logFile: app.logFile)
            )
        }

        self.watchdog = watchdog

        viewController.onInitialLoadFailed = { [weak self] error in
            guard let self else { return }
            fatalAlert(
                app.name,
                failureMessage(
                    "Couldn't start: \(error.localizedDescription)", watchdog: watchdog, logFile: app.logFile))
        }

        do {
            try seed(srcDir: app.resourcesDirectory, dstDir: app.supportDirectory, seeds: app.seeds)
            try watchdog.start()
        } catch {
            fatalAlert(
                app.name,
                failureMessage(
                    "Couldn't start: \(error.localizedDescription)", watchdog: watchdog, logFile: app.logFile)
            )
            return
        }

        let client = Client(healthURL: app.healthURL, healthTimeout: app.healthTimeout)
        client.waitUntilReady { [weak self] ready in
            guard let self else { return }
            if ready {
                viewController.load()
            } else {
                fatalAlert(
                    app.name,
                    failureMessage(
                        "Couldn't start: The server didn't respond in time.", watchdog: watchdog,
                        logFile: app.logFile))
            }
        }
    }

    private func fatalAlert(_ title: String, _ message: String) {
        guard !fatalAlertShown else { return }
        fatalAlertShown = true
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
        NSApp.terminate(nil)
    }

    /// A fatal-alert message: the summary, followed by whatever the server
    /// logged during this run (if anything), followed by the log's path —
    /// so a non-technical recipient sees the relevant text right away, and
    /// anyone who wants the full file still knows where to find it.
    private func failureMessage(_ summary: String, watchdog: ServerWatchdog, logFile: URL) -> String {
        var message = summary
        let log = watchdog.logSinceStart()
        if !log.isEmpty {
            message += "\n\nServer log:\n\(log)"
        }
        message += "\n\nServer log file:\n\(logFile.path)"
        return message
    }

    // MARK: UI construction

    /// The standard menu bar, built by hand (no nib). Edit-menu items, plus
    /// the View menu's Reload and Enter Full Screen, reach WKWebView/NSWindow
    /// directly through the responder chain; Back/Forward and zoom — the
    /// View-menu items that need web-view state — are handled by
    /// ViewController. Returns both the main menu and the window menu
    /// separately — AppKit needs the latter registered on NSApp.windowsMenu
    /// too, to auto-populate it with the live window list, a distinct step
    /// from just nesting it under the main menu.
    private func makeMenu(appName: String) -> (main: NSMenu, windows: NSMenu) {
        let mainMenu = NSMenu()

        // App menu (title is replaced by the system with the process name).
        let appMenu = NSMenu(title: appName)
        appMenu.addItem(
            withTitle: "About \(appName)",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(
            withTitle: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(
            withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        mainMenu.addItem(submenu: appMenu)

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(
            withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        mainMenu.addItem(submenu: fileMenu)

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        mainMenu.addItem(submenu: editMenu)

        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(
            withTitle: "Reload Page", action: NSSelectorFromString("reload:"), keyEquivalent: "r")
        viewMenu.addItem(.separator())
        viewMenu.addItem(
            withTitle: "Back", action: #selector(ViewController.goBack(_:)), keyEquivalent: "[")
        viewMenu.addItem(
            withTitle: "Forward", action: #selector(ViewController.goForward(_:)), keyEquivalent: "]")
        viewMenu.addItem(.separator())
        viewMenu.addItem(
            withTitle: "Actual Size", action: #selector(ViewController.actualSize(_:)), keyEquivalent: "0"
        )
        viewMenu.addItem(
            withTitle: "Zoom In", action: #selector(ViewController.zoomIn(_:)), keyEquivalent: "=")
        viewMenu.addItem(
            withTitle: "Zoom Out", action: #selector(ViewController.zoomOut(_:)), keyEquivalent: "-")
        viewMenu.addItem(.separator())
        let fullScreen = viewMenu.addItem(
            withTitle: "Enter Full Screen",
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        mainMenu.addItem(submenu: viewMenu)

        let windowsMenu = NSMenu(title: "Window")
        windowsMenu.addItem(
            withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowsMenu.addItem(
            withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowsMenu.addItem(.separator())
        windowsMenu.addItem(
            withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)),
            keyEquivalent: "")
        mainMenu.addItem(submenu: windowsMenu)

        return (main: mainMenu, windows: windowsMenu)
    }

    /// Builds the application's single window — title, default size, and the
    /// frame-autosave that remembers size and position across launches —
    /// around a content view controller. Closing the window quits the app;
    /// there is no second window to reopen.
    private func makeWindowController(contentViewController: NSViewController, title: String)
        -> NSWindowController
    {
        let window = NSWindow(contentViewController: contentViewController)
        window.title = title
        // 3:2 default size; the frame autosave takes over after first launch.
        let width: CGFloat = 1200
        window.setContentSize(NSSize(width: width, height: width * 2 / 3))
        window.center()
        window.setFrameAutosaveName("OrbitalMainWindow")
        return NSWindowController(window: window)
    }

    // MARK: Shutdown

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Stop synchronously and answer .terminateNow, never .terminateLater:
        // the deferred reply rides the main dispatch queue, which AppKit's
        // wait loop doesn't drain when terminate was initiated from a
        // run-loop callout (as every fatal alert's is) — the app hung on
        // quit. Blocking is bounded by the stop timeout, and the quit is
        // already in progress.
        watchdog?.stop()
        return .terminateNow
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}

extension NSMenu {
    fileprivate func addItem(submenu: NSMenu) {
        let item = NSMenuItem()
        item.submenu = submenu
        addItem(item)
    }
}
