import Foundation
import Testing
@testable import DictationCore

private final class FakeSecrets: SecretStore, @unchecked Sendable {
    func read() throws -> String? { "sk-test" }
    func write(_ v: String) throws {}
    func delete() throws {}
}

extension StubbedNetwork {
@Suite struct OrderRequestTests {
    private var client: OpenAIClient { OpenAIClient(secrets: FakeSecrets(), session: StubURLProtocol.makeSession()) }

    private func reply(_ content: String, reason: String = "stop") throws -> StubURLProtocol.Result {
        .response(status: 200, body: try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content], "finish_reason": reason]]]))
    }

    @Test func theWholeSentenceAndTheTextAreSent() async throws {
        StubURLProtocol.reset(try reply(#"{"place":"replace","text":" Could you call me tomorrow? "}"#))
        let result = try await client.carryOut("Mic drop, make this formal", on: "call me tmrw", writesIn: .english, names: ["Lumbini"])
        #expect(result == SpokenOrder.Result(place: .replace, text: "Could you call me tomorrow?"))
        let sent = try #require(StubURLProtocol.requests.first)
        #expect(sent.request.url?.path == "/v1/chat/completions")
        let body = try #require(try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages[1]["content"] == "<order>\nMic drop, make this formal\n</order>\n<text>\ncall me tmrw\n</text>")
        #expect(messages[0]["content"] == SpokenOrder.system(writesIn: .english, names: ["Lumbini"]))
        #expect(body["store"] as? Bool == false)
        // OpenAI can only answer with one of the places
        let format = try #require((body["response_format"] as? [String: Any])?["json_schema"] as? [String: Any])
        let schema = try #require(format["schema"] as? [String: Any]), fields = try #require(schema["properties"] as? [String: [String: Any]])
        #expect(format["strict"] as? Bool == true && schema["additionalProperties"] as? Bool == false)
        #expect(Set(schema["required"] as? [String] ?? []) == ["place", "text"])
        #expect(fields["place"]?["enum"] as? [String] == ["replace", "undo", "redo", "not_saved", "no_text", "cannot", "dictation"])
    }

    @Test func anEmptyBoxIsSaidSo() async throws {
        StubURLProtocol.reset(try reply(#"{"place":"no_text","text":""}"#))
        #expect(try await client.carryOut("Mic drop, translate this", on: "").place == .noText)
        #expect(String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self).contains("<no_text>The box is empty.<"))
    }

    /// A whole text is never replaced with part of one, or with something that isn't one.
    @Test(arguments: [(#"{"place":"replace","text":"Could y"#, "length"), ("Sure! Here it is", "stop"), (#"{"place":"somewhere","text":"x"}"#, "stop"), (#"{"place":"replace","text":"  "}"#, "stop")])
    func anAnswerThatIsNoneIsRefused(content: String, reason: String) async throws {
        StubURLProtocol.reset(try reply(content, reason: reason))
        await #expect(throws: DictationError.emptyResponse) { try await client.carryOut("Mic drop, make this formal", on: "call me") }
    }

    /// Which text is meant is for OpenAI to say, when the words aren't plainly its name. It gets the names, never the texts.
    @Test func onlyTheNamesOfSavedTextsAreSent() async throws {
        StubURLProtocol.reset(try reply(#"{"place":"saved: Home address","text":""}"#))
        var list = ClipList()
        for (text, name) in [("12 Example Street, Kathmandu", "Home address"), ("sam@example.com", "")] { list.save(text, name: name, now: Date()) }
        let result = try await client.carryOut("Mic drop, put in where I live", on: "", saved: SavedText.labels(list.favourites.map(SavedText.init)))
        #expect(result == SpokenOrder.Result(place: .saved, text: "Home address"))
        let sent = try #require(StubURLProtocol.requests.first)
        let body = try #require(try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        #expect((body["messages"] as? [[String: String]])?[0]["content"]?.hasSuffix("\nEmail\nHome address") == true)
        #expect(String(decoding: sent.body, as: UTF8.self).contains(#""dictation","saved: Email","saved: Home address"]"#)) // it can't choose another
        #expect(!sent.body.contains(Data("Example Street".utf8)) && !sent.body.contains(Data("sam@".utf8)))
    }

    /// Other requests stay as they were.
    @Test func onlyOrdersAskForAForm() async throws {
        StubURLProtocol.reset(try reply("Hi."))
        _ = try await client.proofread("hi")
        #expect(!String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self).contains("response_format"))
    }
}
}
