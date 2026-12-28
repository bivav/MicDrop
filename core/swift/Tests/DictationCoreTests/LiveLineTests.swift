@testable import DictationCore
import Foundation
import Network
import Synchronization
import Testing

struct LiveLineTests {
    private struct MadeUpKey: SecretStore {
        var key: String? = "sk-made-up"
        func read() throws -> String? { key }
        func write(_ value: String) throws {}
        func delete() throws {}
    }

    @Test func onlyOpenAIIsAskedAndOnlyForWords() throws {
        #expect(LiveSession.url(server: URL(string: "https://api.openai.com/v1")!).absoluteString == "wss://api.openai.com/v1/realtime?intent=transcription")
        let settings = try JSONSerialization.data(withJSONObject: LiveSession.settings(words: ["Bhaktapur", "<b>", "a\nb"]))
        let text = String(decoding: settings, as: UTF8.self)
        #expect(text.contains("Bhaktapur") && !text.contains("<b>") && !text.contains("a\\nb"))
    }

    @Test func eventsAreUnderstood() {
        let kind = "conversation.item.input_audio_transcription."
        #expect(LiveSession.event(in: #"{"type":"\#(kind)delta","delta":"um "}"#) == .more("um "))
        #expect(LiveSession.event(in: #"{"type":"\#(kind)completed","transcript":"um so"}"#) == .whole("um so"))
        #expect(LiveSession.event(in: #"{"type":"error"}"#) == .problem)
        #expect(LiveSession.event(in: "no") == .other)
    }

    /// Nobody answers, or there is no key: it says so quickly, and the recording is used instead.
    @Test func aBrokenLineIsNoticed() async {
        for key in ["sk-made-up", nil] {
            let line = OpenAILiveLine(secrets: MadeUpKey(key: key), server: URL(string: "http://127.0.0.1:9/v1")!)
            line.open()
            line.add(Data(count: 9_600))
            let start = Date(), last = await line.finish()
            #expect(!last.isWhole && last.text.isEmpty && Date().timeIntervalSince(start) < 3)
        }
    }

    private static let ends = [
        ("um so let's meet ", "Um, so let's meet on Tuesday, no, Wednesday at six"),
        ("um so let's meet ", "um so let's meet on Tuesday"),
        ("um so let's meet on tuesday ", "Let's meet."),
        ("", "um so"),
    ]

    /// The final words can differ from those that came while it was said, even early on: they are the ones that count.
    @Test(arguments: ends)
    func theFinalWordsCount(streamed: String, final: String) async throws {
        let last = try await finish(after: streamed, final: final)
        #expect(last.isWhole && last.text == final)
    }

    /// Words were heard, but the end says there were none: the recording is used.
    @Test func anEmptyEndIsNotBelieved() async throws {
        let last = try await finish(after: "um so ", final: "")
        #expect(!last.isWhole)
        let silence = try await finish(after: "", final: "")
        #expect(silence.isWhole && silence.text.isEmpty)
    }

    /// Something ended before the dictation did: its end alone would be only the last part.
    @Test func anEndInBetweenIsNotTheWhole() async throws {
        let last = try await finish(after: "um so ", early: "Um, so", final: "at six")
        #expect(!last.isWhole)
    }

    private func finish(after streamed: String, early: String? = nil, final: String) async throws -> (text: String, isWhole: Bool) {
        let server = try PretendOpenAI(streamed: streamed, early: early, final: final)
        defer { server.stop() }
        let line = OpenAILiveLine(secrets: MadeUpKey(), server: try await server.start(), patience: 3)
        let heard = Mutex(false)
        await MainActor.run { line.onText = { _ in heard.withLock { $0 = true } } }
        line.open()
        line.add(Data(count: LiveSession.piece))
        // Sent isn't heard yet
        for _ in 0..<200 where !(server.hasStreamed && (streamed.isEmpty || heard.withLock { $0 })) { try await Task.sleep(for: .milliseconds(10)) }
        return await line.finish()
    }

    @MainActor private final class Heard { var isSome = false; nonisolated init() {} }

    /// The other end of the line, only on this Mac: `streamed` with the first sound, `final` after the last.
    private final class PretendOpenAI: @unchecked Sendable {
        private let listener: NWListener, streamed: String, early: String?, final: String
        private let queue = DispatchQueue(label: "pretend OpenAI")
        private var said = false
        var hasStreamed: Bool { queue.sync { said } }

        init(streamed: String, early: String?, final: String) throws {
            (self.streamed, self.early, self.final) = (streamed, early, final)
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
            listener = try NWListener(using: parameters)
        }

        func start() async throws -> URL {
            listener.newConnectionHandler = { [self] in $0.start(queue: queue); receive($0) }
            listener.start(queue: queue)
            for _ in 0..<200 where (listener.port?.rawValue ?? 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
            let port = try #require(listener.port)
            return try #require(URL(string: "http://127.0.0.1:\(port.rawValue)/v1"))
        }

        func stop() { listener.cancel() }

        private func receive(_ connection: NWConnection) {
            connection.receiveMessage { [self] data, _, _, error in
                guard error == nil, let data else { return }
                let event = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["type"] as? String
                if event == "input_audio_buffer.append", !said {
                    if let early { tell("completed", ["transcript": early], to: connection) }
                    if !streamed.isEmpty { tell("delta", ["delta": streamed], to: connection) }
                    said = true
                } else if event == "input_audio_buffer.commit" {
                    tell("completed", ["transcript": final], to: connection)
                }
                receive(connection)
            }
        }

        private func tell(_ kind: String, _ more: [String: String], to connection: NWConnection) {
            let event = more.merging(["type": "conversation.item.input_audio_transcription.\(kind)"]) { $1 }
            let context = NWConnection.ContentContext(identifier: kind, metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
            connection.send(content: try? JSONSerialization.data(withJSONObject: event), contentContext: context, completion: .idempotent)
        }
    }

    /// With apps/mac/tools/pretend_openai.py running.
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"] != nil))
    func wordsComeWhileTheyAreSaid() async throws {
        let line = OpenAILiveLine(secrets: MadeUpKey(), server: URL(string: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"]!)!)
        var heard: [String] = []
        line.onText = { heard.append($0) }
        line.open()
        for _ in 0..<4 { line.add(Data(count: 4_800)) }
        for _ in 0..<60 where heard.count < 4 { try await Task.sleep(for: .seconds(0.05)) }
        #expect(heard == ["um ", "um so ", "um so let's ", "um so let's meet "])
        let last = await line.finish()
        #expect(last.isWhole && last.text == "um so let's meet on Tuesday, no, Wednesday at six")
    }
}
