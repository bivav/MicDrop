import AVFoundation
import DictationCore
import Foundation
import Testing
@testable import MicDropMac

/// MicDrop is closed while it listens: a crash, a restart of the Mac, or it is killed.
struct InterruptedTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-test-\(UUID().uuidString)")
    private var history: HistoryStore { HistoryStore(directory: folder) }

    /// Six seconds of a tone, written the way the microphone is.
    private func record(to file: URL) throws -> AVAudioFile {
        let sound = try AVAudioFile(forWriting: file, settings: Recorder.settings)
        let piece = AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: 4_410)!
        piece.frameLength = 4_410
        for n in 0..<4_410 { piece.floatChannelData![0][n] = 0.3 * sin(Float(n) * 0.05) }
        for _ in 0..<60 { try sound.write(from: piece) }
        return sound
    }

    private func seconds(in file: URL) throws -> Double {
        let sound = try AVAudioFile(forReading: file), rate = sound.processingFormat.sampleRate
        let piece = AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: 44_100)!
        var count = 0.0
        while (try? sound.read(into: piece)) != nil, piece.frameLength > 0 { count += Double(piece.frameLength) }
        return count / rate
    }

    /// Nothing closes the file when the app is killed.
    @Test func aRecordingCanBeReadWithoutBeingClosed() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let record = try history.begin(mimeType: Recorder.mimeType, rawMode: false), file = history.audioURL(for: record.id)
        let open = try self.record(to: file)
        #expect(try seconds(in: file) > 3)
        withExtendedLifetime(open) {}
    }

    @Test func theCopyForOpenAIHasAllOfIt() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let record = try history.begin(mimeType: Recorder.mimeType, rawMode: false), file = history.audioURL(for: record.id)
        _ = try self.record(to: file)
        let copy = try #require(try M4A.copy(of: file))
        defer { try? FileManager.default.removeItem(at: copy) }
        #expect(abs(try seconds(in: copy) - seconds(in: file)) < 0.1)
        #expect(try Data(contentsOf: copy).dropFirst(4).prefix(4) == Data("ftyp".utf8))
        try Data(repeating: 1, count: 5_000).write(to: file)
        #expect(try M4A.copy(of: file) == nil) // no sound at all
    }

    @Test func itWaitsOnTheCard() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let record = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
        try history.appendAudio(Data(repeating: 1, count: 5_000), to: record.id)
        #expect(history.all().compactMap(Entry.init).isEmpty) // while it listens
        history.keepInterrupted()
        #expect(history.all().compactMap(Entry.init).map(\.failure) == [MacText.Card.notTyped])
    }

    /// Closed while it was writing: nobody works on it any more, so it needn't wait until that would have taken too long.
    @Test func oneThatWasBeingWrittenWaitsToo() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var record = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
        record.status = .pending
        try history.update(record)
        _ = try history.lease(record.id, until: Date().addingTimeInterval(300), now: Date())
        history.keepInterrupted()
        #expect(history.all().compactMap(Entry.init).count == 1)
    }

    @Test func oneWithoutSoundIsGone() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let empty = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
        var done = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
        done.status = .done
        done.raw = "hello"
        try history.update(done)
        history.keepInterrupted()
        #expect(history.all() == [done])
        #expect(!FileManager.default.fileExists(atPath: history.audioURL(for: empty.id).path))
    }

    /// One that failed before MicDrop recorded like this is an m4a already.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"] != nil))
    func anOlderOneCanStillBeTriedAgain() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let env = ProcessInfo.processInfo.environment, client = OpenAIClient(secrets: SelfTest.FakeKey(), baseURL: URL(string: env["MICDROP_TEST_SERVER"]!)!)
        let record = try history.begin(mimeType: "audio/mp4", rawMode: false)
        let new = folder.appendingPathComponent("new.aac")
        _ = try self.record(to: new)
        let old = try #require(try M4A.copy(of: new))
        defer { try? FileManager.default.removeItem(at: old) }
        try Data(contentsOf: old).write(to: history.audioURL(for: record.id))
        let pipeline = MacPipeline(client: client, history: history, commands: CommandClient(secrets: SelfTest.FakeKey()), words: []) { Material() }
        #expect(await pipeline.process(record.id) == .type("Let's meet on Wednesday at 6."))
    }

    /// Cut off in the middle, as a crash leaves it. The pretend OpenAI only takes what the real one does.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"] != nil))
    func tryingAgainGivesItsWords() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let env = ProcessInfo.processInfo.environment, client = OpenAIClient(secrets: SelfTest.FakeKey(), baseURL: URL(string: env["MICDROP_TEST_SERVER"]!)!)
        let record = try history.begin(mimeType: Recorder.mimeType, rawMode: false), file = history.audioURL(for: record.id)
        _ = try self.record(to: file)
        try (try Data(contentsOf: file)).dropLast(101).write(to: file)
        history.keepInterrupted()
        let pipeline = MacPipeline(client: client, history: history, commands: CommandClient(secrets: SelfTest.FakeKey()), words: []) { Material() }
        #expect(await pipeline.process(record.id) == .type("Let's meet on Wednesday at 6."))
        #expect(history.all().map(\.status) == [.done])
    }
}
