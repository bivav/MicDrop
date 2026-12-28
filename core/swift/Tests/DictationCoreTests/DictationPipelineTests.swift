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

    private func voiceNote(in store: HistoryStore, seconds: TimeInterval = 42) throws -> DictationRecord {
        let sound = FileManager.default.temporaryDirectory.appendingPathComponent("note-\(UUID().uuidString).opus")
        try Data("OggS".utf8).write(to: sound)
        return try store.addVoiceNote(sound, mimeType: "audio/ogg", seconds: seconds)
    }

    @Test func aVoiceNoteIsWrittenDownAsItWasSaid() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"um भोलि aaija, write it in Nepali"}"#), cleanupPath: chat("WRONG")])
        let (p, store, _) = try setup()
        let note = try voiceNote(in: store)
        _ = await p.process(note.id)
        let r = try current(store, note.id)
        #expect(r.status == .done && r.isVoiceNote == true)
        #expect(r.cleaned == EnglishLetters.spellOut("um भोलि aaija, write it in Nepali"), "What they said is no command")
        #expect(StubURLProtocol.requests.map { $0.request.url?.path } == [transcribePath], "Not tidied")
        #expect(StubURLProtocol.requests.first?.request.timeoutInterval == 23, "By its length: the file is small")
        #expect(!FileManager.default.fileExists(atPath: store.audioURL(for: note.id).path))
    }

    /// Always Write In is for what the user says. A friend's words stay in the language they were said in.
    @Test func aVoiceNoteIsNotTranslated() async throws {
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"timi k gardai"}"#), cleanupPath: chat("WRONG")])
        let (_, store, _) = try setup()
        let pipeline = DictationPipeline(client: OpenAIClient(secrets: FakeSecrets(), session: StubURLProtocol.makeSession()), history: store,
                                         settings: AppSettings(writesIn: .english))
        #expect(await pipeline.process(try voiceNote(in: store).id) == .insert("timi k gardai"))
        #expect(StubURLProtocol.requests.count == 1)
    }

    @Test func aVoiceNoteThatFailedCanBeTriedAgain() async throws {
        StubURLProtocol.reset(.failure(.notConnectedToInternet))
        let (p, store, _) = try setup()
        let note = try voiceNote(in: store)
        _ = await p.process(note.id)
        #expect(try current(store, note.id).status == .transcribeFailed)
        #expect(FileManager.default.fileExists(atPath: store.audioURL(for: note.id).path))
        StubURLProtocol.reset(ok("x"), routes: [transcribePath: ok(#"{"text":"aaija"}"#)])
        #expect(await p.process(note.id) == .insert("aaija"))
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
