import Foundation
import Testing
@testable import DictationCore

private final class FakeSecrets: SecretStore, @unchecked Sendable {
    func read() throws -> String? { "sk-test" }
    func write(_ v: String) throws {}
    func delete() throws {}
}

extension StubbedNetwork {
@Suite struct DictationPipelineTests {
    private let transcribePath = "/v1/audio/transcriptions"
    private let cleanupPath = "/v1/chat/completions"

    private func ok(_ s: String) -> StubURLProtocol.Result { .response(status: 200, body: Data(s.utf8)) }
    private func chat(_ s: String) -> StubURLProtocol.Result { ok(#"{"choices":[{"message":{"content":"\#(s)"}}]}"#) }

    private func setup(rawMode: Bool = false, style: WritingStyle = .default, custom: String = "")
        throws -> (DictationPipeline, HistoryStore, DictationRecord) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pipe-\(UUID().uuidString)")
        let store = HistoryStore(directory: dir)
        let rec = try store.begin(mimeType: "audio/mp4", rawMode: rawMode)
        try store.appendAudio(Data("AUDIO".utf8), to: rec.id)
        let client = OpenAIClient(secrets: FakeSecrets(), session: StubURLProtocol.makeSession())
        let pipeline = DictationPipeline(client: client, history: store,
                                         settings: AppSettings(style: style, customCleanupPrompt: custom, maxRecordingSeconds: 120))
        return (pipeline, store, rec)
    }
    private func current(_ store: HistoryStore, _ id: UUID) throws -> DictationRecord {
        try #require(store.all().first { $0.id == id })
    }

    @Test func happyPathInsertsCleanedAndDeletesAudio() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hey so um yeah"}"#), cleanupPath: chat("Hey, yeah.")])
        let (p, store, rec) = try setup()
        #expect(await p.process(rec.id) == .insert("Hey, yeah."))
        let r = try current(store, rec.id)
        #expect(r.status == .done && r.raw == "hey so um yeah" && r.cleaned == "Hey, yeah.")
        #expect(!FileManager.default.fileExists(atPath: store.audioURL(for: rec.id).path))
    }

    /// Raw has no clean-up, so there the speech model alone has to know the names.
    @Test(arguments: [false, true]) func theNamesGoWithEveryRequest(rawMode: Bool) async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"Lumbini is open"}"#), cleanupPath: chat("Lumbini is open.")])
        let (_, store, rec) = try setup(rawMode: rawMode)
        let pipeline = DictationPipeline(client: OpenAIClient(secrets: FakeSecrets(), session: StubURLProtocol.makeSession()), history: store,
                                         settings: AppSettings(names: ["Lumbini"]))
        #expect(await pipeline.process(rec.id) == .insert(rawMode ? "Lumbini is open" : "Lumbini is open."))
        let sent = StubURLProtocol.requests.map { String(decoding: $0.body, as: UTF8.self) }
        #expect(sent.count == (rawMode ? 1 : 2) && sent[0].contains("name=\"keywords[]\"\r\n\r\nLumbini\r\n"))
        if !rawMode { #expect(sent[1].contains("often says these names") && sent[1].contains(": Lumbini.")) }
    }

    /// Whoever always writes in one language can speak any other.
    @Test(arguments: [nil, WritingLanguage.japanese]) func theLanguagesToExpectGoWithTheSpokenLanguage(writesIn: WritingLanguage?) async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"ani sky"}"#), cleanupPath: chat("Ani sky.")])
        let (_, store, rec) = try setup()
        let pipeline = DictationPipeline(client: OpenAIClient(secrets: FakeSecrets(), session: StubURLProtocol.makeSession()), history: store,
                                         settings: AppSettings(writesIn: writesIn))
        #expect(await pipeline.process(rec.id) == .insert("Ani sky."))
        let sent = String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self)
        for language in ["en", "ne"] { #expect(sent.contains("name=\"languages[]\"\r\n\r\n\(language)\r\n") == (writesIn == nil)) }
    }

    /// The keyboard carries it out. Until that is done its words are in History, so nothing is lost when the keyboard goes away.
    @Test(arguments: [false, true]) func anOrderIsNotWritten(rawMode: Bool) async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"Mic drop, translate this in Nepali"}"#), cleanupPath: chat("WRONG")])
        let (p, store, rec) = try setup(rawMode: rawMode)
        #expect(await p.process(rec.id, takesOrders: true) == .order(.init(sentence: "Mic drop, translate this in Nepali")))
        #expect(StubURLProtocol.requests.count == 1)
        #expect(String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self).contains(Trigger.name), "The speech model listens for it")
        let r = try current(store, rec.id)
        #expect(r.status == .rawOnly && r.raw == "Mic drop, translate this in Nepali" && r.processingUntil == nil && r.lastError == nil)
    }

    /// "Mic drop" was all that was said before, so this is the order. A sentence that only ends with it is written.
    @Test func theOrderComesNext() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"Make this formal"}"#), cleanupPath: chat("WRONG")])
        let (p, _, rec) = try setup()
        #expect(await p.process(rec.id, takesOrders: true, isCalled: true) == .order(.init(after: "Make this formal")))
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"He won the debate, mic drop."}"#), cleanupPath: chat("He won the debate, mic drop.")])
        let (next, _, second) = try setup()
        #expect(await next.process(second.id, takesOrders: true) == .insert("He won the debate, mic drop."))
    }

    /// The speech model knows the name, or it writes "make drop". Where no order is taken, as in History, it isn't told.
    @Test(arguments: [false, true]) func theNameIsListenedForWhereOrdersAreTaken(takesOrders: Bool) async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hey"}"#), cleanupPath: chat("Hey.")])
        let (p, _, rec) = try setup()
        _ = await p.process(rec.id, takesOrders: takesOrders)
        #expect(String(decoding: try #require(StubURLProtocol.requests.first).body, as: UTF8.self).contains(Trigger.name) == takesOrders)
    }

    /// "I'll be late. Mic drop, send it": the words are written as a dictation is, and never lost when that fails.
    @Test func wordsBeforeAnOrderAreWritten() async throws {
        StubURLProtocol.reset(ok("x"), routes: [cleanupPath: chat("I'll be late.")])
        let (p, _, _) = try setup()
        #expect(await p.written("um i'll be late", isRaw: false) == "I'll be late.")
        #expect(await p.written("um i'll be late", isRaw: true) == "um i'll be late")
        #expect(StubURLProtocol.requests.count == 1)
        StubURLProtocol.reset(.failure(.notConnectedToInternet))
        #expect(await p.written("um i'll be late", isRaw: false) == "um i'll be late")
    }

    /// "Mic drop is a nice keyboard": OpenAI says it is no order, so it is written as any other dictation, without hearing it again.
    @Test func whatIsNoOrderAfterAllIsWritten() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"mic drop is nice"}"#), cleanupPath: chat("Mic drop is nice.")])
        let (p, store, rec) = try setup()
        #expect(await p.process(rec.id, takesOrders: true) == .order(.init(sentence: "mic drop is nice")))
        #expect(await p.process(rec.id) == .insert("Mic drop is nice."))
        #expect(StubURLProtocol.requests.count == 2)
        #expect(try current(store, rec.id).status == .done)
    }

    /// In History there is no box it could be about.
    @Test func withoutABoxAnOrderIsOnlyWords() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"mic drop, undo"}"#), cleanupPath: chat("Mic drop, undo.")])
        let (p, _, rec) = try setup()
        #expect(await p.process(rec.id) == .insert("Mic drop, undo."))
    }

    @Test func blankTranscriptReturnsNothingAndMakesNoCleanupCall() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"  \n"}"#)])
        let (p, store, rec) = try setup()
        #expect(await p.process(rec.id) == .nothing)
        #expect(StubURLProtocol.requests.count == 1)
        #expect(try current(store, rec.id).status == .empty)
        #expect(!FileManager.default.fileExists(atPath: store.audioURL(for: rec.id).path))
    }

    @Test func transcribeNetworkFailureKeepsAudioAndMarksFailed() async throws {
        StubURLProtocol.reset(.failure(.notConnectedToInternet))
        let (p, store, rec) = try setup()
        let outcome = await p.process(rec.id)
        guard case .failed(.network) = outcome else { Issue.record("got \(outcome)"); return }
        let r = try current(store, rec.id)
        #expect(r.status == .transcribeFailed && r.lastError != nil)
        #expect(FileManager.default.fileExists(atPath: store.audioURL(for: rec.id).path))
    }

    @Test func cleanupFailureInsertsRawAndMarksRawOnly() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hey so um yeah"}"#),
                                                cleanupPath: .response(status: 500, body: Data())])
        let (p, store, rec) = try setup()
        #expect(await p.process(rec.id) == .insert("hey so um yeah"))
        let r = try current(store, rec.id)
        #expect(r.status == .rawOnly && r.raw == "hey so um yeah" && r.lastError != nil)
        #expect(FileManager.default.fileExists(atPath: store.audioURL(for: rec.id).path))
    }

    @Test func emptyCleanupResultTreatedAsFailure() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hello"}"#), cleanupPath: chat("")])
        let (p, store, rec) = try setup()
        #expect(await p.process(rec.id) == .insert("hello"))
        #expect(try current(store, rec.id).status == .rawOnly)
    }

    @Test func rawOnlyRetryReusesStoredRawAndOnlyRerunsCleanup() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hello"}"#),
                                                cleanupPath: .response(status: 500, body: Data())])
        let (p, store, rec) = try setup()
        _ = await p.process(rec.id)
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"WRONG"}"#), cleanupPath: chat("Hello.")])
        #expect(await p.process(rec.id) == .insert("Hello."))
        #expect(StubURLProtocol.requests.count == 1)
        #expect(StubURLProtocol.requests.first?.request.url?.path == cleanupPath)
        let r = try current(store, rec.id)
        #expect(r.status == .done && r.raw == "hello" && r.processingUntil == nil)
    }

    @Test func rawOnlyWithoutStoredRawTranscribesAgain() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hello"}"#), cleanupPath: chat("Hello.")])
        let (p, store, rec) = try setup()
        var r = try current(store, rec.id)
        r.status = .rawOnly
        try store.update(r)
        #expect(await p.process(rec.id) == .insert("Hello."))
        #expect(StubURLProtocol.requests.count == 2)
    }

    @Test(arguments: [DictationRecord.Status.done, .empty])
    func finishedRecordIsNotProcessedAgain(status: DictationRecord.Status) async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hello"}"#), cleanupPath: chat("Hello.")])
        let (p, store, rec) = try setup()
        var r = try current(store, rec.id)
        r.status = status
        try store.update(r)
        #expect(await p.process(rec.id) == .nothing)
        #expect(StubURLProtocol.requests.isEmpty)
        #expect(try current(store, rec.id).status == status)
    }

    @Test func unexpiredLeaseSkipsProcessing() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hello"}"#), cleanupPath: chat("Hello.")])
        let (p, store, rec) = try setup()
        var r = try current(store, rec.id)
        r.status = .pending
        r.processingUntil = Date().addingTimeInterval(20)
        try store.update(r)
        #expect(await p.process(rec.id) == .nothing)
        #expect(StubURLProtocol.requests.isEmpty)
        #expect(try current(store, rec.id) == r)
    }

    @Test func expiredLeaseIsTakenOverAndCleared() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hello"}"#), cleanupPath: chat("Hello.")])
        let (p, store, rec) = try setup()
        var r = try current(store, rec.id)
        r.status = .pending
        r.processingUntil = Date().addingTimeInterval(-1)
        try store.update(r)
        #expect(await p.process(rec.id) == .insert("Hello."))
        let done = try current(store, rec.id)
        #expect(done.status == .done && done.processingUntil == nil)
    }

    @Test func leaseIsHeldWhileTranscribing() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hey"}"#), cleanupPath: chat("Hey.")])
        let gate = StubURLProtocol.Gate(path: transcribePath)
        StubURLProtocol.setGate(gate)
        defer { StubURLProtocol.setGate(nil) }
        let (p, store, rec) = try setup()
        let task = Task { await p.process(rec.id) }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async { gate.started.wait(); c.resume() }
        }
        let during = try current(store, rec.id)
        #expect(during.isLeased(at: Date()))
        #expect(store.recoverable(now: Date()).isEmpty)
        #expect(await p.process(rec.id) == .nothing) // a second process (e.g. the app) backs off
        gate.release.signal()
        #expect(await task.value == .insert("Hey."))
        #expect(try current(store, rec.id).processingUntil == nil)
    }

    /// Otherwise the app would take a long recording over, and pay for it twice.
    @Test func leaseOutlastsALongTranscription() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hey"}"#), cleanupPath: chat("Hey.")])
        let gate = StubURLProtocol.Gate(path: transcribePath)
        StubURLProtocol.setGate(gate)
        defer { StubURLProtocol.setGate(nil) }
        let (p, store, rec) = try setup()
        try store.appendAudio(Data(count: 300 * 8000), to: rec.id) // five minutes
        let task = Task { await p.process(rec.id) }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async { gate.started.wait(); c.resume() }
        }
        let during = try current(store, rec.id)
        gate.release.signal()
        #expect(during.isLeased(at: Date().addingTimeInterval(75)))
        _ = await task.value
    }

    @Test func transcribeFailureClearsLease() async throws {
        StubURLProtocol.reset(.failure(.notConnectedToInternet))
        let (p, store, rec) = try setup()
        _ = await p.process(rec.id)
        #expect(try current(store, rec.id).processingUntil == nil)
    }

    @Test func rawModeSkipsCleanup() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hey so um yeah"}"#)])
        let (p, store, rec) = try setup(rawMode: true)
        #expect(await p.process(rec.id) == .insert("hey so um yeah"))
        #expect(StubURLProtocol.requests.count == 1)
        let r = try current(store, rec.id)
        #expect(r.status == .done && r.cleaned == r.raw)
    }

    /// As people text. What was heard keeps its signs, for History and for Balanced and Polish afterwards.
    @Test(arguments: [nil, WritingLanguage.english]) func rawHasGapsInsteadOfCommasAndFullStops(writesIn: WritingLanguage?) async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"La la, ma aauchu. Traffic thiyo."}"#), cleanupPath: chat("OK, I'm coming. There was traffic.")])
        let (_, store, rec) = try setup(rawMode: true)
        let pipeline = DictationPipeline(client: OpenAIClient(secrets: FakeSecrets(), session: StubURLProtocol.makeSession()), history: store,
                                         settings: AppSettings(writesIn: writesIn))
        let typed = writesIn == nil ? "La la ma aauchu.. Traffic thiyo.." : "OK I'm coming.. There was traffic.."
        #expect(await pipeline.process(rec.id) == .insert(typed))
        let r = try current(store, rec.id)
        #expect(r.raw == "La la, ma aauchu. Traffic thiyo." && r.cleaned == typed)
    }

    @Test func whatWasHeardLiveIsNotSentAgain() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"from the recording"}"#)])
        let (p, store, rec) = try setup(rawMode: true)
        #expect(await p.process(rec.id, heard: "hey so um in Nepali") == .insert("hey so um"))
        #expect(StubURLProtocol.requests.isEmpty)
        #expect(try current(store, rec.id).status == .done)
        // Nothing came: the recording may know more
        let (again, _, other) = try setup(rawMode: true)
        #expect(await again.process(other.id, heard: "") == .insert("from the recording"))
    }

    @Test func usesCustomPromptFromSettings() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hi"}"#), cleanupPath: chat("Hi")])
        let (p, _, rec) = try setup(style: .polish, custom: "MY PROMPT")
        _ = await p.process(rec.id)
        let req = try #require(StubURLProtocol.requests.last)
        let json = try #require(try JSONSerialization.jsonObject(with: req.body) as? [String: Any])
        let messages = try #require(json["messages"] as? [[String: String]])
        #expect(messages[0]["content"] == CleanupPrompt.custom("MY PROMPT", script: nil))
    }

    @Test func sendsLevelPromptAsSystemMessage() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hi"}"#), cleanupPath: chat("Hi")])
        let (p, _, rec) = try setup(style: .polish)
        _ = await p.process(rec.id)
        let req = try #require(StubURLProtocol.requests.last)
        let json = try #require(try JSONSerialization.jsonObject(with: req.body) as? [String: Any])
        let messages = try #require(json["messages"] as? [[String: String]])
        #expect(messages[0]["content"] == CleanupPrompt.prompt(for: .polish))
    }
    private func requestBody(_ req: StubURLProtocol.Captured) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: req.body) as? [String: Any])
    }

    @Test func processOfDeletedRecordDoesNotRecreateIt() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hey"}"#), cleanupPath: chat("Hey.")])
        let (p, store, rec) = try setup()
        try store.delete(id: rec.id)
        #expect(await p.process(rec.id) == .nothing)
        #expect(store.all().isEmpty)
    }

    @Test func cancelledProcessLeavesDeletedRecordDeleted() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"hey"}"#), cleanupPath: chat("Hey.")])
        let gate = StubURLProtocol.Gate(path: transcribePath)
        StubURLProtocol.setGate(gate)
        let (p, store, rec) = try setup()
        let task = Task { await p.process(rec.id) }
        // The transcription request is now in flight and blocked: delete + cancel, then let the response through.
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async { gate.started.wait(); c.resume() }
        }
        try store.delete(id: rec.id)
        task.cancel()
        gate.release.signal()
        let outcome = await task.value
        if case .insert = outcome { Issue.record("cancelled dictation must not insert, got \(outcome)") }
        #expect(store.all().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.audioURL(for: rec.id).path))
        StubURLProtocol.setGate(nil)
    }
}
}
