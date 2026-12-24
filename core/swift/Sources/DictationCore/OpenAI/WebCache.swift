import Foundation

extension URLSession {
    /// For every request to OpenAI. `URLSession.shared` keeps requests in a file on disk, with the key and the
    /// messages in plain text; this one keeps nothing. It doesn't follow redirects, which could take the key or the
    /// message to another host.
    public static let openAI: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// iOS's own cache of web requests, which this app must not leave anything in.
public enum WebCache {
    /// Turns the cache off and deletes what earlier versions left in it. Call before anything else uses the network.
    public static func turnOff() {
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0)
        guard let id = Bundle.main.bundleIdentifier,
              let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        erase(in: caches.appendingPathComponent(id))
    }

    static func erase(in directory: URL) {
        for name in ["Cache.db", "Cache.db-wal", "Cache.db-shm", "fsCachedData"] {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}
