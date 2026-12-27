import AVFoundation
import DictationCore
import XCTest
@testable import MicDrop

/// A sound file that another app shared, with made-up answers (`TryOut`).
@MainActor
final class VoiceNoteTests: XCTestCase {
    private static let note = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../shared/pictures/voice-note.opus")
    private var folder: URL!
    private var store: HistoryStore!
    private var model: AppModel!

    override func setUp() async throws {
        MadeUpAnswers.wait = 0.05
        MadeUpAnswers.answer = nil
        MadeUpAnswers.isOffline = false
        folder = FileManager.default.temporaryDirectory.appending(path: "note-\(UUID().uuidString)")
        store = HistoryStore(directory: folder.appending(path: "History"))
        model = AppModel(history: { [store] in store }, client: { TryOut.client })
    }

    override func tearDown() async throws {
        MadeUpAnswers.answer = nil
        MadeUpAnswers.isOffline = false
        try? FileManager.default.removeItem(at: folder)
    }

    private func sound(_ name: String, _ data: Data) throws -> URL {
        let file = folder.appending(path: name)
        try data.write(to: file)
        return file
    }

    func testItIsWrittenDownInHistory() async throws {
        MadeUpAnswers.answer = "um bholi aaija, in Nepali"
        await model.take(Self.note)
        let record = try XCTUnwrap(store.all().first)
        XCTAssertEqual(store.all().count, 1)
        XCTAssertEqual(record.cleaned, "um bholi aaija, in Nepali")
        XCTAssertEqual(record.status, .done)
        XCTAssertEqual(record.mimeType, "audio/ogg")
        XCTAssertEqual(record.duration, 2, accuracy: 0.1)
        XCTAssertEqual(model.page, .history)
        XCTAssertEqual(model.voiceNote, record.id, "It is open")
        XCTAssertEqual(model.records.first?.cleaned, record.cleaned, "The page shows it")
        XCTAssertNil(model.voiceNoteProblem)
        XCTAssertTrue(FileManager.default.fileExists(atPath: Self.note.path))
    }

    func testWithoutAConnectionItCanBeTriedAgain() async throws {
        MadeUpAnswers.isOffline = true
        await model.take(Self.note)
        let record = try XCTUnwrap(store.all().first)
        XCTAssertEqual(record.status, .transcribeFailed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.audioURL(for: record.id).path))
    }

    /// OpenAI takes neither this one nor what Voice Memos can make.
    func testAnotherKindIsMadeIntoOneOpenAITakes() async throws {
        MadeUpAnswers.isOffline = true // so that the sound is still there
        let file = folder.appending(path: "memo.caf"), format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        do {
            let sound = try AVAudioFile(forWriting: file, settings: format.settings)
            let silence = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
            silence.frameLength = 44_100
            try sound.write(from: silence)
        }
        XCTAssertNil(SoundFile.type(start: try Data(contentsOf: file)))
        await model.take(file)
        let record = try XCTUnwrap(store.all().first)
        XCTAssertEqual(record.mimeType, "audio/mp4")
        XCTAssertEqual(SoundFile.type(start: try Data(contentsOf: store.audioURL(for: record.id))), "audio/mp4")
    }

    func testWhatIsNotSoundIsNotKept() async throws {
        await model.take(try sound("letter.opus", Data("Dear all".utf8)))
        XCTAssertEqual(model.voiceNoteProblem, Strings.History.cannotOpen)
        XCTAssertTrue(store.all().isEmpty)
        XCTAssertEqual(model.page, .home, "There is nothing to see")
    }

    func testWhatIsTooBigIsNotSent() async throws {
        var wav = Data("RIFF".utf8)
        func number(_ value: UInt32, bytes: Int = 4) { wav.append(contentsOf: withUnsafeBytes(of: value.littleEndian) { Array($0.prefix(bytes)) }) }
        let size = UInt32(SoundFile.mostBytes)
        number(size + 36); wav.append(Data("WAVEfmt ".utf8)); number(16); number(1, bytes: 2); number(1, bytes: 2)
        number(16_000); number(32_000); number(2, bytes: 2); number(16, bytes: 2); wav.append(Data("data".utf8)); number(size)
        wav.append(Data(count: Int(size)))
        let asked = MadeUpAnswers.asked
        await model.take(try sound("long.wav", wav))
        XCTAssertEqual(model.voiceNoteProblem, Strings.History.tooBig)
        XCTAssertTrue(store.all().isEmpty)
        XCTAssertEqual(MadeUpAnswers.asked, asked)
    }

    /// iOS puts a copy in the app's own folder and leaves it there.
    func testTheCopyThatIOSMadeIsDeleted() async throws {
        let inbox = URL.documentsDirectory.appending(path: "Inbox")
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let copy = inbox.appending(path: "\(UUID().uuidString).opus")
        try FileManager.default.copyItem(at: Self.note, to: copy)
        await model.take(copy)
        XCTAssertEqual(store.all().first?.status, .done)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
    }

    func testWithHistoryOffItGoesAfterItWasRead() async throws {
        let kept = AppSettings.current.keepsHistory
        defer { AppSettings.save(keepsHistory: kept) }
        for keeps in [true, false] {
            var old = try store.addVoiceNote(Self.note, mimeType: "audio/ogg", seconds: 2, now: Date().addingTimeInterval(-2 * 3600))
            old.status = .done
            try store.update(old)
            AppSettings.save(keepsHistory: keeps)
            model.didBecomeActive()
            XCTAssertEqual(store.all().contains { $0.id == old.id }, keeps)
        }
    }

    func testOtherAppsOfferMicDropForSound() throws {
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]])
        XCTAssertEqual(types.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }, ["public.audio"])
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "LSSupportsOpeningDocumentsInPlace") as? Bool, false)
    }
}
