import Foundation

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    enum Result: Sendable {
        case response(status: Int, body: Data)
        case failure(URLError.Code)
    }
    struct Captured: Sendable { let request: URLRequest; let body: Data }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: Result = .response(status: 200, body: Data())
    nonisolated(unsafe) private static var captured: [Captured] = []

    static func reset(_ result: Result) {
        lock.lock(); defer { lock.unlock() }
        handler = result; captured = []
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
        let result = Self.handler
        Self.lock.unlock()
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
