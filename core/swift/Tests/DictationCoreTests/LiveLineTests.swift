@testable import DictationCore
import Foundation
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
