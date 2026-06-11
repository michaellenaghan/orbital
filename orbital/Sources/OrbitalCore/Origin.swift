import Foundation

/// The web view's permanent handle to the server's origin: the URL to load,
/// and the same-origin test that decides which navigations stay inside the
/// window. Held by ViewController for the app's whole life — distinct from
/// Client, which only matters during launch.
package struct Origin {
    private let host: String
    private let port: UInt16
    package let openURL: URL

    package init(host: String = "127.0.0.1", port: UInt16, openURL: URL) {
        self.host = host
        self.port = port
        self.openURL = openURL
    }

    /// Deliberately not "localhost": the app's origin is 127.0.0.1, and
    /// localhost is a *different* browser origin (separate localStorage,
    /// cookies, …) even though it reaches the same server. Scheme is checked
    /// too — the app's origin is always http, so https:// to the same
    /// host:port is a different origin, not a coincidence to let through.
    package func isSameOrigin(_ url: URL) -> Bool {
        url.scheme == "http" && url.host == host && url.port == Int(port)
    }
}
