import AVFoundation
import DictationCore
import SwiftUI
import UIKit
import XCTest
@testable import MicDrop

/// A sound file that another app shares, until it is read above the keys. With made-up answers (`TryOut`).
@MainActor
final class VoiceNoteTests: XCTestCase {
    private static let note = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../shared/pictures/voice-note.opus")
    private let box = PretendBox()
    private lazy var host = PretendHost(box)
    private let views = UIView()
    private var folder: URL!
    private var store: HistoryStore!
    private var inbox: VoiceNoteInbox!
    private var keyboard: KeyboardModel!

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        MadeUpAnswers.wait = 0.05
        MadeUpAnswers.answer = "um bholi aaija, in Nepali"
        MadeUpAnswers.isOffline = false
        folder = FileManager.default.temporaryDirectory.appending(path: "note-\(UUID().uuidString)")
        store = HistoryStore(directory: folder.appending(path: "History"))
        inbox = VoiceNoteInbox(directory: folder.appending(path: "Inbox"))
        keyboard = newKeyboard()
    }

    override func tearDown() async throws {
        keyboard?.willDisappear()
        MadeUpAnswers.answer = nil
        MadeUpAnswers.isOffline = false
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func newKeyboard() -> KeyboardModel {
        let model = KeyboardModel(recorder: WebAudioRecorder(hostView: views), history: store, inbox: inbox)
        model.host = host
        return model
    }

    private func share(_ files: URL...) async throws -> String? {
        await SharedSounds.save(try files.map { try XCTUnwrap(NSItemProvider(contentsOf: $0)) }, to: inbox)
    }

    private func sound(_ name: String, _ data: Data) throws -> URL {
        let file = folder.appending(path: name)
        try data.write(to: file)
        return file
    }

    private func wait(until isTrue: () -> Bool) async throws {
        for _ in 0..<500 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isTrue())
    }

    // MARK: - Sharing

    func testItWaitsForTheKeyboard() async throws {
        let asked = MadeUpAnswers.asked, problem = try await share(Self.note)
        XCTAssertNil(problem)
        XCTAssertTrue(store.all().isEmpty, "Two programs must not write History at once")
        XCTAssertEqual(MadeUpAnswers.asked, asked, "It can't ask OpenAI")
        inbox.empty(into: store)
        let record = try XCTUnwrap(store.all().first)
        XCTAssertEqual(record.mimeType, "audio/ogg")
        XCTAssertEqual(record.duration, 2, accuracy: 0.1)
        XCTAssertEqual(try Data(contentsOf: store.audioURL(for: record.id)), try Data(contentsOf: Self.note))
    }

    /// The keyboard shows it, so nothing has to be read or tapped away first. Without eyes on it, it is said.
    func testItGoesByItselfOnceItIsSaved() {
        XCTAssertNil(ShareCard.Outcome(problem: nil, isReadAloud: false))
        XCTAssertEqual(ShareCard.Outcome(problem: nil, isReadAloud: true)?.text, Strings.VoiceNote.saved)
        for isReadAloud in [true, false] {
            XCTAssertEqual(ShareCard.Outcome(problem: Strings.VoiceNote.tooBig, isReadAloud: isReadAloud)?.text, Strings.VoiceNote.tooBig)
        }
    }

    /// OpenAI takes neither this one nor what Voice Memos can make.
    func testAnotherKindIsMadeIntoOneOpenAITakes() async throws {
        let file = folder.appending(path: "memo.caf"), format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        do {
            let sound = try AVAudioFile(forWriting: file, settings: format.settings)
            let silence = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
            silence.frameLength = 44_100
            try sound.write(from: silence)
        }
        XCTAssertNil(SoundFile.type(start: try Data(contentsOf: file)))
        let problem = try await share(file)
        XCTAssertNil(problem)
        inbox.empty(into: store)
        let record = try XCTUnwrap(store.all().first)
        XCTAssertEqual(record.mimeType, "audio/mp4")
        XCTAssertEqual(SoundFile.type(start: try Data(contentsOf: store.audioURL(for: record.id))), "audio/mp4")
    }

    func testWhatIsNotSoundIsNotKept() async throws {
        for file in [try sound("letter.opus", Data("Dear all".utf8)), try sound("letter.txt", Data("Dear all".utf8))] {
            let problem = try await share(file)
            XCTAssertEqual(problem, Strings.VoiceNote.cannotRead)
        }
        inbox.empty(into: store)
        XCTAssertTrue(store.all().isEmpty)
    }

    func testWhatIsTooBigIsNotKept() async throws {
        var wav = Data("RIFF".utf8)
        func number(_ value: UInt32, bytes: Int = 4) { wav.append(contentsOf: withUnsafeBytes(of: value.littleEndian) { Array($0.prefix(bytes)) }) }
        let size = UInt32(SoundFile.mostBytes)
        number(size + 36); wav.append(Data("WAVEfmt ".utf8)); number(16); number(1, bytes: 2); number(1, bytes: 2)
        number(16_000); number(32_000); number(2, bytes: 2); number(16, bytes: 2); wav.append(Data("data".utf8)); number(size)
        wav.append(Data(count: Int(size)))
        let problem = try await share(try sound("long.wav", wav))
        XCTAssertEqual(problem, Strings.VoiceNote.tooBig)
        inbox.empty(into: store)
        XCTAssertTrue(store.all().isEmpty)
    }

    /// Of what the app has, only the folder that it shares with the keyboard.
    func testWhatTakesTheFileCannotReadTheKey() throws {
        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL), share = try XCTUnwrap(Bundle(url: plugIns.appending(path: "MicDropShare.appex")))
        XCTAssertNotNil(share.object(forInfoDictionaryKey: "AppGroup"))
        XCTAssertNil(share.object(forInfoDictionaryKey: "KeychainAccessGroup"))
        let rights = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Share/Share.entitlements"), encoding: .utf8)
        XCTAssertFalse(rights.contains("keychain"))
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes"), "Or MicDrop would be there twice")
    }

    // MARK: - Above the keys

    func testItIsReadAboveTheKeys() async throws {
        _ = try await share(Self.note)
        keyboard.willAppear()
        XCTAssertEqual(keyboard.notes.map(\.status), [.pending], "It says that it is being written down")
        XCTAssertTrue(keyboard.showsNotes)
        try await wait { keyboard.notes.first?.status == .done }
        XCTAssertEqual(VoiceNoteCard.words(of: keyboard.notes), "um bholi aaija, in Nepali")
        XCTAssertEqual(box.before, "", "It is never typed")
        keyboard.type("h")
        XCTAssertEqual(box.before.lowercased(), "h", "The keys type the answer")
        XCTAssertTrue(keyboard.showsNotes)
    }

    func testItStaysUntilItIsClosed() async throws {
        _ = try await share(Self.note)
        keyboard.willAppear()
        try await wait { keyboard.notes.first?.status == .done }
        keyboard.willDisappear()
        keyboard = newKeyboard()
        keyboard.willAppear()
        XCTAssertEqual(keyboard.notes.count, 1)
        keyboard.closeNotes()
        XCTAssertFalse(keyboard.showsNotes)
        keyboard.willDisappear()
        keyboard = newKeyboard()
        keyboard.willAppear()
        XCTAssertTrue(keyboard.notes.isEmpty)
        XCTAssertEqual(store.all().map(\.cleaned), ["um bholi aaija, in Nepali"], "It is in History")
    }

    func testSeveralAreBelowEachOther() async throws {
        _ = try await share(Self.note, Self.note)
        keyboard.willAppear()
        try await wait { keyboard.notes.map(\.status) == [.done, .done] }
        XCTAssertEqual(VoiceNoteCard.words(of: keyboard.notes), "um bholi aaija, in Nepali\n\num bholi aaija, in Nepali")
    }

    func testWithoutAConnectionItCanBeTriedAgain() async throws {
        MadeUpAnswers.isOffline = true
        _ = try await share(Self.note)
        keyboard.willAppear()
        try await wait { keyboard.notes.first?.status == .transcribeFailed }
        let record = try XCTUnwrap(store.all().first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.audioURL(for: record.id).path))
        MadeUpAnswers.isOffline = false
        keyboard.retryNotes()
        XCTAssertEqual(keyboard.notes.map(\.status), [.pending])
        try await wait { keyboard.notes.first?.status == .done }
    }

    func testItIsNotThereInAPasswordBox() async throws {
        _ = try await share(Self.note)
        box.isSecureTextEntry = true
        keyboard.willAppear()
        XCTAssertFalse(keyboard.showsNotes)
        box.isSecureTextEntry = false
        keyboard.textDidChange()
        XCTAssertTrue(keyboard.showsNotes)
    }

    /// All the keys stay where they are, below it.
    func testTheKeyboardIsTallerForIt() async throws {
        let short = VoiceNoteCard.height(of: [DictationRecord(cleaned: "Hi", status: .done, mimeType: "")], width: 393)
        let long = [DictationRecord(cleaned: String(repeating: "Bholi aaija na. ", count: 100), status: .done, mimeType: "")]
        XCTAssertGreaterThan(VoiceNoteCard.height(of: long, width: 393), short)
        XCTAssertLessThan(VoiceNoteCard.height(of: long, width: 393), short + 5 * 25, "The rest scrolls")
    }

    /// iOS blurs what is near the edge of a scroll view: that was the first line, on iOS 27 also when nothing is scrolled.
    func testNothingIsBlurred() async throws {
        _ = try await share(Self.note)
        keyboard.willAppear()
        let card = UIHostingController(rootView: VoiceNoteCard(model: keyboard))
        let window = try show(card)
        defer { window.isHidden = true }
        func scrollViews(in view: UIView) -> [UIScrollView] { view.subviews.flatMap { ($0 as? UIScrollView).map { [$0] } ?? scrollViews(in: $0) } }
        let views = scrollViews(in: card.view)
        XCTAssertEqual(views.count, 1)
        for view in views {
            XCTAssertTrue([view.topEdgeEffect, view.bottomEdgeEffect, view.leftEdgeEffect, view.rightEdgeEffect].allSatisfy(\.isHidden))
        }
    }

    /// On its side the same words need fewer lines.
    func testItIsAsHighAsItsWordsAfterTurningThePhone() async throws {
        struct Scenes: Decodable { let content: KeyboardModel.SceneContent }
        let json = try Data(contentsOf: Self.note.deletingLastPathComponent().appending(path: "scenes.json"))
        let controller = KeyboardViewController(), window = try show(controller)
        defer { window.isHidden = true }
        controller.stage("voice-note", try JSONDecoder().decode(Scenes.self, from: json).content)
        window.layoutIfNeeded()
        let upright = controller.stagedHeight
        window.frame.size.width = 852
        window.layoutIfNeeded()
        XCTAssertLessThan(controller.stagedHeight, upright)
        window.frame.size.width = 393
        window.layoutIfNeeded()
        XCTAssertEqual(controller.stagedHeight, upright)
    }

    private func show(_ controller: UIViewController) throws -> UIWindow {
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 400)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    // MARK: - History

    func testTheAppWritesItDownToo() async throws {
        _ = try await share(Self.note)
        let app = AppModel(history: { [store] in store }, client: { TryOut.client }, inbox: inbox)
        app.didBecomeActive()
        try await wait { store.all().first?.status == .done }
        XCTAssertEqual(store.all().map(\.isVoiceNote), [true])
    }

    func testWithHistoryOffItGoesAfterItWasRead() async throws {
        let kept = AppSettings.current.keepsHistory
        defer { AppSettings.save(keepsHistory: kept) }
        let app = AppModel(history: { [store] in store }, client: { TryOut.client }, inbox: inbox)
        for keeps in [true, false] {
            var old = try store.addVoiceNote(Self.note, mimeType: "audio/ogg", seconds: 2, now: Date().addingTimeInterval(-2 * 3600))
            old.status = .done
            try store.update(old)
            AppSettings.save(keepsHistory: keeps)
            app.didBecomeActive()
            XCTAssertEqual(store.all().contains { $0.id == old.id }, keeps)
        }
    }
}
