import Foundation
import Network
import Testing
@testable import DictationCore

struct RedirectTests {
    /// A redirect could send the key or the message to another host.
    @Test(.timeLimit(.minutes(1))) func redirectsAreNotFollowed() async throws {
        let other = try await LocalServer { "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" }
        let address = "http://127.0.0.1:\(other.port)/elsewhere"
        let openAI = try await LocalServer {
            "HTTP/1.1 307 Temporary Redirect\r\nLocation: \(address)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        }
        defer { openAI.stop(); other.stop() }
        let client = OpenAIClient(secrets: OneKey(), baseURL: URL(string: "http://127.0.0.1:\(openAI.port)/v1")!)
        await #expect(throws: DictationError.server(307)) {
            _ = try await client.cleanup(transcript: "x", systemPrompt: "p")
        }
        #expect(openAI.connections == 1)
        #expect(other.connections == 0)
    }

    private struct OneKey: SecretStore {
        func read() throws -> String? { "sk-test" }
        func write(_ value: String) throws {}
        func delete() throws {}
    }
}

/// Answers every connection on this Mac with the same text, and counts them.
private final class LocalServer: @unchecked Sendable {
    private let listener: NWListener
    private let lock = NSLock()
    private var count = 0
    var port: UInt16 { listener.port?.rawValue ?? 0 }
    var connections: Int { lock.withLock { count } }

    init(answer: @escaping @Sendable () -> String) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            self?.lock.withLock { self?.count += 1 }
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                connection.send(content: Data(answer().utf8), contentContext: .finalMessage, completion: .contentProcessed { _ in })
            }
        }
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { [listener] state in
                if case .ready = state { listener.stateUpdateHandler = nil; ready.resume() }
            }
            listener.start(queue: .global())
        }
    }

    func stop() { listener.cancel() }
}
