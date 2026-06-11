import AppKit

MainActor.assumeIsolated {
    // Without this, AppKit adds Show Tab Bar / Show All Tabs to the View
    // menu and ⌘T — meaningless for a single-window app.
    NSWindow.allowsAutomaticWindowTabbing = false

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
