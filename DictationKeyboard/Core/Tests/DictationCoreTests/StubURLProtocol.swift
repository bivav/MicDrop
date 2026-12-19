import Foundation
import Testing

/// Parent for every suite that uses `StubURLProtocol`'s shared static state; `.serialized` applies to nested suites,
/// so those suites never run concurrently with each other.
@Suite(.serialized) enum StubbedNetwork {}

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    enum Result: Sendable {
        case response(status: Int, body: Data)
        case failure(URLError.Code)
    }
    struct Captured: Sendable { let request: URLRequest; let body: Data }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: Result = .response(status: 200, body: Data())
    nonisolated(unsafe) private static var routes: [String: Result] = [:]
    nonisolated(unsafe) private static var captured: [Captured] = []

    /// A request to `path` signals `started`, then blocks until `release` is signalled.
    struct Gate: Sendable {
        let path: String
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
    }
    nonisolated(unsafe) private static var gate: Gate?
    static func setGate(_ g: Gate?) { lock.lock(); gate = g; lock.unlock() }

    /// `routes` maps a request URL path (e.g. "/v1/chat/completions") to its own result; other paths get `result`.
    static func reset(_ result: Result, routes: [String: Result] = [:]) {
        lock.lock(); defer { lock.unlock() }
        handler = result; self.routes = routes; captured = []; gate = nil
    }
    static var requests: [Captured] {
        lock.lock(); defer { lock.unlock() }
        return captured
    }
    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                body.append(buf, count: n)
            }
            stream.close()
        }
        Self.lock.lock()
        Self.captured.append(Captured(request: request, body: body))
        let result = Self.routes[request.url?.path ?? ""] ?? Self.handler
        let gate = Self.gate?.path == request.url?.path ? Self.gate : nil
        Self.lock.unlock()
        if let gate { gate.started.signal(); gate.release.wait() }
        switch result {
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .response(let status, let data):
            let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}
