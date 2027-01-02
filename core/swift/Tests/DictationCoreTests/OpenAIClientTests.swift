import Foundation
import Testing
@testable import DictationCore

private final class FakeSecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    init(_ value: String?) { self.value = value }
    func read() throws -> String? { lock.lock(); defer { lock.unlock() }; return value }
    func write(_ v: String) throws { lock.lock(); defer { lock.unlock() }; value = v }
    func delete() throws { lock.lock(); defer { lock.unlock() }; value = nil }
}

extension StubbedNetwork {
@Suite struct OpenAIClientTests {
    private func client(key: String? = "sk-test") -> OpenAIClient {
        OpenAIClient(secrets: FakeSecretStore(key), session: StubURLProtocol.makeSession())
    }
    private func tempAudio() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("a-\(UUID().uuidString).m4a")
        try Data("AUDIO".utf8).write(to: url)
        return url
    }
    private func ok(_ s: String) -> StubURLProtocol.Result { .response(status: 200, body: Data(s.utf8)) }

    @Test func transcribeSendsMultipartWithModelAndFile() async throws {
        StubURLProtocol.reset(ok(#"{"text":"hey so um yeah\n"}"#))
        let file = try tempAudio()
        let text = try await client().transcribe(audioFile: file, mimeType: "audio/mp4")
        #expect(text == "hey so um yeah")
        let req = try #require(StubURLProtocol.requests.first)
        #expect(req.request.url?.path == "/v1/audio/transcriptions")
        #expect(req.request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        let body = String(decoding: req.body, as: UTF8.self)
        #expect(body.contains("name=\"model\"\r\n\r\ngpt-transcribe"))
        #expect(body.contains("name=\"response_format\"\r\n\r\njson"))
        #expect(body.contains("name=\"prompt\"\r\n\r\n\(TranscriptionHint.default)\r\n"))
        #expect(!body.contains("name=\"language\""))
        #expect(body.contains("filename=\"audio.m4a\""))

        _ = try await client().transcribe(audioFile: file, mimeType: "audio/webm")
        let webm = String(decoding: try #require(StubURLProtocol.requests.last).body, as: UTF8.self)
        #expect(webm.contains("filename=\"audio.webm\""))

        try (SaidSound.header + Data(count: 480)).write(to: file) // it was never closed
        _ = try await client().transcribe(audioFile: file, mimeType: SaidSound.mimeType)
        let wav = try #require(StubURLProtocol.requests.last).body
        #expect(String(decoding: wav, as: UTF8.self).contains("filename=\"audio.wav\""))
        #expect(wav.range(of: SaidSound.closed(SaidSound.header + Data(count: 480))) != nil)
    }

    /// `URLSession.shared` writes requests, key included, to a cache file outside the Keychain.
    @Test func requestsAreNeverKeptOnDisk() {
        let config = URLSession.openAI.configuration
        #expect(config.urlCache == nil)
        #expect(config.requestCachePolicy == .reloadIgnoringLocalCacheData)
        #expect(URLSession.openAI !== URLSession.shared)
    }

    @Test func aLongRecordingGetsMoreTime() async throws {
        StubURLProtocol.reset(ok(#"{"text":"hi"}"#))
        func timeout(seconds: Int) async throws -> TimeInterval {
            let file = try tempAudio()
            try Data(count: seconds * 8000).write(to: file) // 64 kbps
            _ = try await client().transcribe(audioFile: file, mimeType: "audio/mp4")
            return try #require(StubURLProtocol.requests.last).request.timeoutInterval
        }
        #expect(try await timeout(seconds: 5) == 16)
        #expect(try await timeout(seconds: 60) == 27)
        #expect(try await timeout(seconds: 300) == 75)
    }

    /// The names go to the speech model itself: Raw has no clean-up that could put them right.
    @Test func transcribeSendsTheNames() async throws {
        let file = try tempAudio()
        StubURLProtocol.reset(ok(#"{"text":"Lumbini is open"}"#))
        #expect(try await client().transcribe(audioFile: file, mimeType: "audio/mp4", names: ["Lumbini", "Pashupatinath Temple"]) == "Lumbini is open")
        let body = String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self)
        #expect(body.contains("name=\"keywords[]\"\r\n\r\nLumbini\r\n") && body.contains("name=\"keywords[]\"\r\n\r\nPashupatinath Temple\r\n"))
        StubURLProtocol.reset(ok(#"{"text":"hi"}"#))
        _ = try await client().transcribe(audioFile: file, mimeType: "audio/mp4")
        #expect(!String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self).contains("keywords"))
    }

    /// OpenAI doesn't say how many names it takes. A dictation is never lost to one: it is sent again without them.
    @Test func namesThatAreRefusedDontStopADictation() async throws {
        let file = try tempAudio()
        StubURLProtocol.reset(.response(status: 400, body: Data("{}".utf8)))
        await #expect(throws: DictationError.server(400)) { try await client().transcribe(audioFile: file, mimeType: "audio/mp4", names: ["Lumbini"]) }
        #expect(StubURLProtocol.requests.count == 2)
        #expect(!String(decoding: try #require(StubURLProtocol.requests.last).body, as: UTF8.self).contains("keywords"))
        // Nothing else is tried twice
        StubURLProtocol.reset(.response(status: 500, body: Data("{}".utf8)))
        await #expect(throws: DictationError.server(500)) { try await client().transcribe(audioFile: file, mimeType: "audio/mp4", names: ["Lumbini"]) }
        #expect(StubURLProtocol.requests.count == 1)
    }

    /// Without them the speech model guesses, and takes Nepali for Hindi or English.
    @Test func transcribeSendsTheLanguagesToExpect() async throws {
        let file = try tempAudio()
        StubURLProtocol.reset(ok(#"{"text":"hi"}"#))
        _ = try await client().transcribe(audioFile: file, mimeType: "audio/mp4", languages: ["en", "ne"])
        let body = String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self)
        #expect(body.contains("name=\"languages[]\"\r\n\r\nen\r\n") && body.contains("name=\"languages[]\"\r\n\r\nne\r\n"))
    }

    /// OpenAI refuses a whole request over a language it doesn't know. The names aren't to blame then, so they stay.
    @Test func languagesThatAreRefusedDontStopADictation() async throws {
        let file = try tempAudio()
        StubURLProtocol.reset(.response(status: 400, body: Data("{}".utf8)))
        await #expect(throws: DictationError.server(400)) {
            try await client().transcribe(audioFile: file, mimeType: "audio/mp4", names: ["Lumbini"], languages: ["ne"])
        }
        let sent = StubURLProtocol.requests.map { String(decoding: $0.body, as: UTF8.self) }
        #expect(sent.map { $0.contains("languages[]") } == [true, false, false])
        #expect(sent.map { $0.contains("keywords[]") } == [true, true, false])
    }

    @Test func cleanupSendsWrappedTranscriptAndStoreFalse() async throws {
        StubURLProtocol.reset(ok(#"{"choices":[{"message":{"content":"  What time is it?\n"}}]}"#))
        let out = try await client().cleanup(transcript: "what time is it", systemPrompt: CleanupPrompt.prompt(for: .balanced))
        #expect(out == "What time is it?")
        let req = try #require(StubURLProtocol.requests.first)
        #expect(req.request.url?.path == "/v1/chat/completions")
        let json = try #require(try JSONSerialization.jsonObject(with: req.body) as? [String: Any])
        #expect(json["store"] as? Bool == false)
        #expect(json["model"] as? String == "gpt-6-luna")
        #expect(json["reasoning_effort"] as? String == "none")
        #expect(json["verbosity"] as? String == "low")
        #expect(json["max_completion_tokens"] as? Int == 400)
        #expect(json["temperature"] == nil)
        #expect(json["max_tokens"] == nil)
        let messages = try #require(json["messages"] as? [[String: String]])
        #expect(messages[0]["role"] == "system")
        #expect(messages[0]["content"] == CleanupPrompt.prompt(for: .balanced))
        #expect(messages[1]["content"] == "<transcript>\nwhat time is it\n</transcript>")
    }

    @Test func proofreadSendsProofreadPromptAndWrappedText() async throws {
        StubURLProtocol.reset(ok(#"{"choices":[{"message":{"content":"I don't know.\n"}}]}"#))
        let out = try await client().proofread("i dont no")
        #expect(out == "I don't know.")
        let req = try #require(StubURLProtocol.requests.first)
        #expect(req.request.url?.path == "/v1/chat/completions")
        let json = try #require(try JSONSerialization.jsonObject(with: req.body) as? [String: Any])
        #expect(json["model"] as? String == "gpt-6-luna")
        #expect(json["store"] as? Bool == false)
        let messages = try #require(json["messages"] as? [[String: String]])
        #expect(messages[0]["content"] == ProofreadPrompt.system)
        #expect(messages[1]["content"] == "<text>\ni dont no\n</text>")
    }

    /// A typed message has its names right already.
    @Test func onlyWhatWasSaidIsRewrittenWithTheNames() async throws {
        for isSpoken in [true, false] {
            StubURLProtocol.reset(ok(#"{"choices":[{"message":{"content":"Lumbini is open."}}]}"#))
            _ = try await client().rewrite("lum beanie is open", as: .balanced, isSpoken: isSpoken, names: ["Lumbini"])
            let sent = try #require(StubURLProtocol.requests.first)
            let json = try #require(try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
            let prompt = try #require((json["messages"] as? [[String: String]])?[0]["content"])
            #expect(prompt == SpokenNames.told(Rewrite.balanced.prompt(isSpoken: isSpoken), isSpoken ? ["Lumbini"] : []))
        }
    }

    @Test(arguments: Rewrite.allCases)
    func rewriteSendsItsPromptAndTheWrappedText(rewrite: Rewrite) async throws {
        StubURLProtocol.reset(ok(#"{"choices":[{"message":{"content":"How about Wednesday?\n"}}]}"#))
        let out = try await client().rewrite("how abt wensday", as: rewrite)
        #expect(out == "How about Wednesday?")
        let req = try #require(StubURLProtocol.requests.first)
        #expect(req.request.url?.path == "/v1/chat/completions")
        let json = try #require(try JSONSerialization.jsonObject(with: req.body) as? [String: Any])
        #expect(json["store"] as? Bool == false)
        let messages = try #require(json["messages"] as? [[String: String]])
        #expect(messages[0]["content"] == rewrite.prompt())
        #expect(messages[1]["content"] == "<text>\nhow abt wensday\n</text>")

        _ = try await client().rewrite("malai bholi phone gara", as: rewrite, isSpoken: true, script: .nepali)
        let last = try #require(StubURLProtocol.requests.last), sent = try #require(try JSONSerialization.jsonObject(with: last.body) as? [String: Any])
        #expect((sent["messages"] as? [[String: String]])?[0]["content"] == rewrite.prompt(isSpoken: true, script: .nepali))
    }

    @Test func longMessagesGetRoomForTheWholeReply() async throws {
        StubURLProtocol.reset(ok(#"{"choices":[{"message":{"content":"x"},"finish_reason":"stop"}]}"#))
        _ = try await client().proofread(String(repeating: "abcd ", count: 500))
        let req = try #require(StubURLProtocol.requests.first)
        let json = try #require(try JSONSerialization.jsonObject(with: req.body) as? [String: Any])
        #expect(json["max_completion_tokens"] as? Int == 5000)
        #expect(req.request.timeoutInterval == 18)
    }

    @Test func aReplyThatWasCutOffIsRefused() async {
        StubURLProtocol.reset(ok(#"{"choices":[{"message":{"content":"Only the first ha"},"finish_reason":"length"}]}"#))
        await #expect(throws: DictationError.emptyResponse) { try await client().proofread("x") }
    }

    @Test func cleanupEmptyChoicesThrowsEmptyResponse() async {
        StubURLProtocol.reset(ok(#"{"choices":[]}"#))
        await #expect(throws: DictationError.emptyResponse) {
            try await client().cleanup(transcript: "x", systemPrompt: "p")
        }
    }

    @Test func status401MapsToInvalidAPIKey() async throws {
        let file = try tempAudio()
        StubURLProtocol.reset(.response(status: 401, body: Data()))
        await #expect(throws: DictationError.invalidAPIKey) {
            try await client().transcribe(audioFile: file, mimeType: "audio/mp4")
        }
        await #expect(throws: DictationError.invalidAPIKey) {
            try await client().cleanup(transcript: "x", systemPrompt: "p")
        }
        await #expect(throws: DictationError.invalidAPIKey) { try await client().validateKey() }
    }

    @Test func validateKeyUsesGetModels() async throws {
        StubURLProtocol.reset(ok("{}"))
        try await client().validateKey()
        let req = try #require(StubURLProtocol.requests.first)
        #expect(req.request.httpMethod == "GET")
        #expect(req.request.url?.path == "/v1/models")
        #expect(req.request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
    }

    @Test func missingKeyThrowsWithoutNetworkCall() async throws {
        StubURLProtocol.reset(ok("x"))
        let file = try tempAudio()
        await #expect(throws: DictationError.missingAPIKey) {
            try await client(key: nil).transcribe(audioFile: file, mimeType: "audio/mp4")
        }
        await #expect(throws: DictationError.missingAPIKey) {
            try await client(key: nil).cleanup(transcript: "x", systemPrompt: "p")
        }
        #expect(StubURLProtocol.requests.isEmpty)
    }

    @Test func urlErrorNotConnectedMapsToNetwork() async {
        StubURLProtocol.reset(.failure(.notConnectedToInternet))
        do {
            try await client().validateKey()
            Issue.record("expected throw")
        } catch {
            guard case .network(let msg) = error else { Issue.record("wrong error \(error)"); return }
            #expect(!msg.isEmpty)
        }
    }

    @Test func timedOutMapsToTimeout() async {
        StubURLProtocol.reset(.failure(.timedOut))
        await #expect(throws: DictationError.timeout) {
            try await client().cleanup(transcript: "x", systemPrompt: "p")
        }
    }

    @Test(arguments: [
        (429, #"{"error":{"message":"You exceeded your current quota","type":"insufficient_quota","code":"insufficient_quota"}}"#, DictationError.noCredit),
        (429, #"{"error":{"message":"No credits","type":"insufficient_quota","code":"credit_balance_exhausted"}}"#, .noCredit),
        (429, #"{"error":{"message":"Limit","type":"insufficient_quota","code":"project_spend_limit_exceeded"}}"#, .spendLimit),
        (429, #"{"error":{"message":"Your account is not active","type":"billing_not_active","code":"billing_not_active"}}"#, .noCredit),
        (429, #"{"error":{"message":"Rate limit reached","type":"requests","code":"rate_limit_exceeded"}}"#, .busy),
        (429, "", .busy),
        (503, "", .busy),
        (403, #"{"error":{"message":"Project does not have access to model","code":"model_not_found"}}"#, .notAllowed),
        (404, #"{"error":{"message":"The model does not exist","code":"model_not_found"}}"#, .notAllowed),
        (403, #"{"error":{"message":"Country not supported","code":"unsupported_country_region_territory"}}"#, .unsupportedPlace),
    ])
    func refusalsSayWhatIsWrong(status: Int, body: String, error: DictationError) async {
        StubURLProtocol.reset(.response(status: status, body: Data(body.utf8)))
        await #expect(throws: error) { try await client().cleanup(transcript: "x", systemPrompt: "p") }
    }

    /// The list of models can be read without credit, so it alone can't tell that a key works.
    @Test func aKeyWithoutCreditIsNoticedWhenItIsSaved() async {
        let broke = #"{"error":{"code":"insufficient_quota"}}"#
        StubURLProtocol.reset(ok("{}"), routes: ["/v1/chat/completions": .response(status: 429, body: Data(broke.utf8))])
        await #expect(throws: DictationError.noCredit) { try await client().validateKey() }
    }

    @Test func status500MapsToServer500() async {
        StubURLProtocol.reset(.response(status: 500, body: Data()))
        await #expect(throws: DictationError.server(500)) {
            try await client().cleanup(transcript: "x", systemPrompt: "p")
        }
    }

    @Test func blankTranscriptionReturnsEmptyString() async throws {
        StubURLProtocol.reset(ok(#"{"text":"  \n"}"#))
        let text = try await client().transcribe(audioFile: try tempAudio(), mimeType: "audio/mp4")
        #expect(text == "")
    }

    @Test func undecodableTranscriptionBodyThrowsEmptyResponse() async throws {
        let file = try tempAudio()
        StubURLProtocol.reset(ok("hey so um yeah"))
        await #expect(throws: DictationError.emptyResponse) {
            try await client().transcribe(audioFile: file, mimeType: "audio/mp4")
        }
    }

    @Test func chipTextForInvalidKey() {
        #expect(DictationError.invalidAPIKey.chipText == "OpenAI key rejected — update it in the app")
    }
}
}
