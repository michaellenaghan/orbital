import Foundation

/// The launch-time prober: is the server ready once it's started. Used
/// exactly once, by the launch sequence — distinct from Origin, which
/// ViewController holds for the app's whole life.
package final class Client {
    private let healthURL: URL
    private let healthTimeout: TimeInterval

    /// Reused across probes: a fresh session per poll would be wasteful, and we
    /// want a short request timeout (the default is 60s) so a hung connection
    /// can't outlast the readiness deadline.
    private static let probeSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        return URLSession(configuration: config)
    }()

    package init(healthURL: URL, healthTimeout: TimeInterval) {
        self.healthURL = healthURL
        self.healthTimeout = healthTimeout
    }

    /// Polls the health URL until it answers 2xx or the timeout passes.
    /// Completion is called on the main queue.
    package func waitUntilReady(
        interval: TimeInterval = 0.1,
        completion: @escaping (Bool) -> Void
    ) {
        let deadline = Date().addingTimeInterval(healthTimeout)
        func attempt() {
            probe(url: healthURL) { ok in
                if ok {
                    completion(true)
                } else if Date() > deadline {
                    completion(false)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: attempt)
                }
            }
        }
        attempt()
    }

    /// One-shot health check. Completion is called on the main thread.
    private func probe(url: URL, completion: @escaping (Bool) -> Void) {
        let task = Client.probeSession.dataTask(with: url) { _, response, _ in
            let ok = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
            // RunLoop.main.perform, not DispatchQueue.main.async: the final
            // failing completion shows a modal alert — a nested run loop,
            // which won't service the main dispatch queue while we're still
            // inside an active DispatchQueue.main.async callout.
            RunLoop.main.perform { completion(ok) }
        }
        task.resume()
    }
}
