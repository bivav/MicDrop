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
        #expect(fields["place"]?["enum"] as? [String] == SpokenOrder.Place.allCases.filter { $0 != .noText }.map(\.rawValue), "There is a text")
    }

    /// They are in the text already. A text of which only the end was read says so, or "make this shorter" would seem to be about all of it.
    @Test func whatWasSaidBeforeAndAPartAreSentAsSuch() async throws {
        StubURLProtocol.reset(try reply(#"{"place":"add","text":"Happy birthday!"}"#))
        let result = try await client.carryOut("Mic drop, add a wish", on: "Hi Ram. See you", saidBefore: "See you", isWhole: false)
        #expect(result == SpokenOrder.Result(place: .add, text: "Happy birthday!"))
        let sent = try #require(StubURLProtocol.requests.first)
        let body = try #require(try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        #expect((body["messages"] as? [[String: String]])?[1]["content"]
            == "<order>\nMic drop, add a wish\n</order>\n<said_before>\nSee you\n</said_before>\n<text part=\"the end of a longer text\">\nHi Ram. See you\n</text>")
    }

    /// The box is only emptied when that is said in so many words: an answer that got lost isn't one.
    @Test func onlyClearEmptiesTheBox() async throws {
        StubURLProtocol.reset(try reply(#"{"place":"clear","text":""}"#))
        #expect(try await client.carryOut("Mic drop, delete everything", on: "call me") == SpokenOrder.Result(place: .clear))
    }

    /// The AI now and then writes a part of a Hinglish message in Hindi letters.
    @Test(arguments: [("Mic drop, ek message likho", "Aaj ka din accha hai. खुश रहो!", false), ("Mic drop, write this in Hindi", "Aaj ka din accha hai. खुश रहो!", true), ("Mic drop, translate this", "मंगलवार की meeting के लिए files भेज दो", true)])
    func aMessageHasOneKindOfLetters(order: String, answer: String, stays: Bool) async throws {
        StubURLProtocol.reset(try reply(String(decoding: try JSONEncoder().encode(["place": "replace", "text": answer]), as: UTF8.self)))
        let text = try await client.carryOut(order, on: "").text
        #expect((text == answer) == stays && EnglishLetters.missing(in: text) == stays)
    }

    @Test func aSentenceInHindiLettersBeginsWithACapital() {
        #expect(EnglishLetters.evened("Aaj ka din aapka accha ho! खुश रहो. Bye").contains("! Khush"))
        #expect(EnglishLetters.evened("aaj ka din accha hai. खुश रहो").contains(". khush"))
    }

    /// "We have two ideas: Mic Drop, and Voice": it would take the place of all that is in the box.
    @Test func anAnswerThatOnlySaysItBackIsNoOrder() async throws {
        StubURLProtocol.reset(try reply(#"{"place":"replace","text":"Mic Drop and Voice."}"#))
        #expect(try await client.carryOut("Mic Drop, and Voice.", on: "We have two ideas:", saidBefore: "We have two ideas:").place == .dictation)
        #expect(SpokenOrder.isEcho("We have two ideas: Mic Drop, and Voice.", of: "Mic drop, and voice", after: "We have two ideas:"))
        #expect(!SpokenOrder.isEcho("I'm out.", of: "Mic drop, I'm out.") && !SpokenOrder.isEcho("", of: "Mic drop, delete it"))
    }

    @Test func anEmptyBoxIsSaidSo() async throws {
        StubURLProtocol.reset(try reply(#"{"place":"no_text","text":""}"#))
        #expect(try await client.carryOut("Mic drop, translate this", on: "").place == .noText)
        #expect(String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self).contains("<no_text>The box is empty.<"))
        // "Write a better one"
        StubURLProtocol.reset(try reply(#"{"place":"replace","text":""}"#))
        #expect(try await client.carryOut("Mic drop, write a better one", on: "").place == .noText)
    }

    /// A whole text is never replaced with part of one, or with something that isn't one.
    @Test(arguments: [(#"{"place":"replace","text":"Could y"#, "length"), ("Sure! Here it is", "stop"), (#"{"place":"somewhere","text":"x"}"#, "stop"), (#"{"place":"replace","text":"  "}"#, "stop")])
    func anAnswerThatIsNoneIsRefused(content: String, reason: String) async throws {
        StubURLProtocol.reset(try reply(content, reason: reason))
        await #expect(throws: DictationError.emptyResponse) { try await client.carryOut("Mic drop, make this formal", on: "call me") }
    }

    /// Other requests stay as they were.
    @Test func onlyOrdersAskForAForm() async throws {
        StubURLProtocol.reset(try reply("Hi."))
        _ = try await client.proofread("hi")
        #expect(!String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self).contains("response_format"))
    }
}
}
