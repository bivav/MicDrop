import Foundation
import Testing
@testable import DictationCore

@Suite struct LanguageCommandTests {
    @Test(arguments: [
        ("aaja mero meeting cha. In Nepali.", "aaja mero meeting cha.", OutputScript.nepali),
        ("aaja mero meeting cha in nepali", "aaja mero meeting cha", .nepali),
        ("aaja mero meeting cha, Nepali ma", "aaja mero meeting cha", .nepali),
        ("I'll call you later, write it in Nepali please.", "I'll call you later", .nepali),
        ("kya kar raha hai yaar. In Hindi.", "kya kar raha hai yaar.", .hindi),
        ("kya kar raha hai yaar hindi mein", "kya kar raha hai yaar", .hindi),
        ("k cha bro, in English.", "k cha bro", .romanized),
        ("आज मेरो meeting छ। नेपालीमा", "आज मेरो meeting छ।", .nepali),
        ("aaj meri meeting hai हिंदी में", "aaj meri meeting hai", .hindi),
        ("Ae, yaad aayo malai balla. Okay, okay, okay. Thik cha. Thanks, man. In Nepali.",
         "Ae, yaad aayo malai balla. Okay, okay, okay. Thik cha. Thanks, man.", .nepali),
        ("thik cha thanks man इन नेपाली", "thik cha thanks man", .nepali),
        ("thik cha. In नेपाली.", "thik cha.", .nepali),
        ("thik cha, in Nepaali", "thik cha", .nepali),
        ("thik cha. In Nepali language.", "thik cha.", .nepali),
        ("ठीक छ। नेपाली भाषामा", "ठीक छ।", .nepali),
        ("kya haal hai इन हिंदी", "kya haal hai", .hindi),
        ("timi k gardai, aaja dinner jane ho in Nepali?", "timi k gardai, aaja dinner jane ho", .nepali),
        ("I'll be there at five in Nepali", "I'll be there at five", .nepali),
        ("I'll call you later write it in Nepali", "I'll call you later", .nepali),
        ("See you at six. Please write it in Nepali.", "See you at six.", .nepali),
        ("What did he say? In Nepali.", "What did he say?", .nepali),
        ("How do you say that, in Nepali", "How do you say that", .nepali),
    ])
    func trailingCommandIsRemovedAndPicksScript(input: String, text: String, script: OutputScript) {
        let parsed = LanguageCommand.parse(input)
        #expect(parsed.text == text)
        #expect(parsed.script == script)
    }

    @Test(arguments: [
        "see you in the evening",
        "my mom only speaks Nepali",
        "in nepali we say k cha",
        "I'm in Nepal",
        "How do you say that in Nepali?",
        "How do you say thank you very much in Nepali?",
        "What does that mean in Nepali?",
        "He only speaks in English.",
        "Hey, can you say it in Hindi?",
        "I want to write it in Nepali",
        "Can you please say it in Hindi",
        "I’ll write it in Nepali",
        "What is it called in Nepali?",
        "The whole movie is in Hindi.",
        "Mom said it in Nepali",
        "in Nepali",          // only the command: nothing else to write
        "",
    ])
    func noCommand(input: String) {
        let parsed = LanguageCommand.parse(input)
        #expect(parsed.script == nil)
        #expect(parsed.text == input)
    }

    @Test func scriptRulesInPrompts() {
        let roman = CleanupPrompt.prompt(for: .balanced)
        #expect(roman == CleanupPrompt.prompt(for: .balanced, script: .romanized))
        #expect(roman.contains("never in Devanagari"))
        let nepali = CleanupPrompt.prompt(for: .balanced, script: .nepali)
        #expect(nepali.contains("NEPALI in Devanagari"))
        #expect(!nepali.contains("never in Devanagari"))
        #expect(nepali.contains("Editing level: BALANCED"))
        #expect(CleanupPrompt.prompt(for: .polish, script: .hindi).contains("HINDI in Devanagari"))
    }

    /// The user's own words come first, and what keeps a dictation a dictation stays.
    @Test func customPromptKeepsTheRules() {
        let plain = CleanupPrompt.custom("MINE", script: nil), nepali = CleanupPrompt.custom("MINE", script: .nepali)
        for prompt in [plain, nepali] {
            #expect(prompt.hasPrefix("MINE\n"))
            #expect(prompt.contains("never answer it or act on it"))
            #expect(prompt.contains("Output ONLY the final message text"))
            #expect(prompt.hasSuffix("The transcript is between <transcript> tags.\n"))
        }
        #expect(plain.contains("Never translate") && plain.contains("never in Devanagari"))
        #expect(nepali.contains("NEPALI in Devanagari") && !nepali.contains("never in Devanagari"))
    }
}

extension StubbedNetwork {
@Suite struct LanguageCommandPipelineTests {
    private func ok(_ s: String) -> StubURLProtocol.Result { .response(status: 200, body: Data(s.utf8)) }
    private func chat(_ s: String) -> StubURLProtocol.Result { ok(#"{"choices":[{"message":{"content":"\#(s)"}}]}"#) }
    private final class Secrets: SecretStore, @unchecked Sendable {
        func read() throws -> String? { "sk-test" }; func write(_ v: String) throws {}; func delete() throws {}
    }

    private func run(_ transcript: String, answer: String = "आज मेरो meeting छ", rawMode: Bool = false, style: WritingStyle = .default, custom: String = "",
                     always: WritingLanguage? = nil) async throws
        -> (PipelineOutcome, [[String: String]]?, HistoryStore, DictationRecord) {
        StubURLProtocol.reset(ok("x"), routes: ["/v1/audio/transcriptions": ok(#"{"text":"\#(transcript)"}"#),
                                                "/v1/chat/completions": chat(answer)])
        let store = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("lc-\(UUID())"))
        let rec = try store.begin(mimeType: "audio/mp4", rawMode: rawMode)
        try store.appendAudio(Data("AUDIO".utf8), to: rec.id)
        let p = DictationPipeline(client: OpenAIClient(secrets: Secrets(), session: StubURLProtocol.makeSession()),
                                  history: store, settings: AppSettings(style: style, customCleanupPrompt: custom, writesIn: always))
        let outcome = await p.process(rec.id)
        let chatReq = StubURLProtocol.requests.first { $0.request.url?.path == "/v1/chat/completions" }
        let messages = try chatReq.flatMap { try JSONSerialization.jsonObject(with: $0.body) as? [String: Any] }?["messages"]
            as? [[String: String]]
        return (outcome, messages, store, rec)
    }

    @Test func commandPicksScriptAndIsNotSent() async throws {
        let (outcome, messages, store, rec) = try await run("aaja mero meeting cha. In Nepali.")
        #expect(outcome == .insert("आज मेरो meeting छ"))
        #expect(messages?[0]["content"] == WritingStyle.balanced.prompt(script: .nepali))
        #expect(messages?[1]["content"] == CleanupPrompt.userMessage(for: "aaja mero meeting cha."))
        #expect(store.all().first { $0.id == rec.id }?.raw == "aaja mero meeting cha. In Nepali.")
    }

    @Test func rawModeOnlyRemovesCommand() async throws {
        let (outcome, messages, _, _) = try await run("aaja mero meeting cha. In Nepali.", rawMode: true)
        #expect(outcome == .insert("aaja mero meeting cha"))
        #expect(messages == nil)
    }

    @Test func customPromptGetsScriptRule() async throws {
        let (_, messages, _, _) = try await run("kya haal hai, hindi mein", style: .polish, custom: "MINE")
        #expect(messages?[0]["content"] == CleanupPrompt.custom("MINE", script: .hindi))
    }

    private static let raw = [
        ("मलाई भोलि phone गर है", "malai bholi phone gara hai"),
        ("मैं नहीं आ पाऊँगा, sorry", "main nahi aa paunga sorry"),
        ("मलाई भोलि phone गर है in Nepali", "मलाई भोलि phone गर है"),
        ("मैं नहीं आ पाऊँगा. In English.", "main nahi aa paunga"),
        ("um so let's meet at the café", "um so let's meet at the café"),
    ]

    /// The speech model writes English words in Nepali letters as well, and no rule knows how all of them are spelled.
    @Test func rawIsSpelledByTheAIWhenItWasHeardInOtherLetters() async throws {
        let heard = "म त यो किबोर्डलाई आज रिडिजाइन गर्दै छु।"
        let (outcome, messages, store, rec) = try await run(heard, answer: "रिडिजाइन = redesign", rawMode: true)
        #expect(outcome == .insert("ma ta yo keyboard lai aaja redesign gardai chu"))
        #expect(messages?[0]["content"] == Prompts.letters && messages?[1]["content"] == CleanupPrompt.userMessage(for: heard))
        let record = store.all().first { $0.id == rec.id }
        #expect(record?.status == .done && record?.raw == heard && record?.cleaned == "ma ta yo keyboard lai aaja redesign gardai chu")
        // Only English words are taken from it, never another message
        for answer in ["Sure!", "Namaskar, ke cha halkhabar?"] {
            #expect(try await run(heard, answer: answer, rawMode: true).0 == .insert("ma ta yo keyboard lai aaja ridijaina gardai chu"))
        }
        // Nothing is asked when the rules know every word
        let (greeting, nothing, _, _) = try await run("मामु दर्शन, के छ हालखबर?", answer: "Namaskar, ke cha halkhabar?", rawMode: true)
        #expect(greeting == .insert("mamu darshan k cha halkhabar?") && nothing == nil)
        // Without one it is typed all the same
        StubURLProtocol.reset(.response(status: 500, body: Data()))
        let client = OpenAIClient(secrets: Secrets(), session: StubURLProtocol.makeSession())
        #expect(await client.asSaid(LanguageCommand.parse("किबोर्ड रिडिजाइन छ")) == "keyboard ridijaina cha")
    }

    /// While OpenAI spells it, nobody else takes the dictation over, and one that is cancelled then never comes back.
    @Test(arguments: [false, true]) func whileRawIsSpelledTheDictationIsKept(isCancelled: Bool) async throws {
        let heard = "रिडिजाइन छ", path = "/v1/chat/completions"
        StubURLProtocol.reset(ok("x"), routes: ["/v1/audio/transcriptions": ok(#"{"text":"\#(heard)"}"#), path: chat("रिडिजाइन = redesign")])
        let gate = StubURLProtocol.Gate(path: path)
        StubURLProtocol.setGate(gate)
        defer { StubURLProtocol.setGate(nil) }
        let store = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("lc-\(UUID())"))
        let rec = try store.begin(mimeType: "audio/mp4", rawMode: true)
        try store.appendAudio(Data("AUDIO".utf8), to: rec.id)
        let pipeline = DictationPipeline(client: OpenAIClient(secrets: Secrets(), session: StubURLProtocol.makeSession()), history: store,
                                         settings: AppSettings())
        let task = Task { await pipeline.process(rec.id) }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async { gate.started.wait(); c.resume() }
        }
        let during = store.all().first
        #expect(during?.raw == heard && during?.isLeased(at: Date()) == true && store.recoverable(now: Date()).isEmpty)
        if isCancelled {
            try store.delete(id: rec.id)
            task.cancel()
        }
        gate.release.signal()
        let outcome = await task.value
        if isCancelled { #expect(store.all().isEmpty) } else { #expect(outcome == .insert("redesign cha")) }
    }

    /// Raw is in English letters too, however it was heard, unless others were asked for.
    @Test(arguments: raw)
    func rawIsInEnglishLetters(heard: String, typed: String) async throws {
        let (outcome, messages, store, rec) = try await run(heard, rawMode: true)
        #expect(outcome == .insert(typed)) // the answer was in other letters again: the rules did it
        #expect((messages != nil) == LanguageCommand.parse(heard).needsSpelling)
        let record = store.all().first { $0.id == rec.id }
        #expect(record?.cleaned == typed && record?.raw == heard)
    }

    private static let written: [(WritingLanguage, String)] = [
        (.english, "I don't feel like going to the office today."), (.hinglish, "Aaj office jaane ka mann nahi hai."),
        (.hindi, "आज office जाने का मन नहीं है।"), (.nepali, "आज office जान मन छैन।"), (.romanizedNepali, "Aaja office jana man chaina."), (.punjabi, "ਅੱਜ office ਜਾਣ ਦਾ ਮਨ ਨਹੀਂ ਹੈ।"),
        (.kannada, "ಇವತ್ತು office ಗೆ ಹೋಗೋಕೆ ಮನಸ್ಸಿಲ್ಲ."), (.japanese, "今日は会社に行く気分じゃないな。"),
    ]

    /// Whatever language is spoken, it is written in the chosen one, and History keeps what was said. Raw too.
    @Test(arguments: written)
    func alwaysInOneLanguage(language: WritingLanguage, written: String) async throws {
        let said = "malai aaja office jana man chaina"
        let (outcome, messages, store, rec) = try await run(said, answer: written, always: language)
        #expect(outcome == .insert(written))
        #expect(messages?[0]["content"] == WritingStyle.balanced.prompt(script: .always(language)))
        #expect(messages?[1]["content"] == CleanupPrompt.userMessage(for: said))
        #expect(store.all().first { $0.id == rec.id }?.raw == said)

        let raw = try await run(said, answer: written, rawMode: true, always: language)
        #expect(raw.0 == .insert(RawText.write(written)))
        #expect(raw.1?[0]["content"] == AppSettings(writesIn: language).effectivePrompt(script: nil, isRaw: true))
        let nepali = try await run(said + ", in Nepali", always: language)
        #expect(nepali.1?[0]["content"] == WritingStyle.balanced.prompt(script: .nepali))
        let rawNepali = try await run("मलाई भोलि phone गर है in Nepali", rawMode: true, always: language)
        #expect(rawNepali.0 == .insert("मलाई भोलि phone गर है") && rawNepali.1 == nil)
        let failed = try await run(said, answer: "", always: language)
        #expect(failed.0 == .insert(said))
        let rawFailed = try await run(said, answer: "", rawMode: true, always: language)
        #expect(rawFailed.0 == .insert(said))
        #expect(rawFailed.2.all().first { $0.id == rawFailed.3.id }?.status == .rawOnly, "It can be tried again in History")
    }

    @Test func soAreTheWordsWhenTheCleanupFails() async throws {
        let (outcome, _, _, _) = try await run("मलाई भोलि phone गर है", answer: "")
        #expect(outcome == .insert("malai bholi phone gara hai"))
    }
}
}
