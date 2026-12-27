import DictationCore
import UIKit
import WebKit
import XCTest

/// The keyboard is closed while it writes: nothing is typed, and it says what came of it when it is open again. With a tone instead of
/// the microphone and made-up answers (`TryOut`).
@MainActor
final class ClosedMeanwhileTests: XCTestCase {
    private let box = PretendBox()
    private lazy var host = PretendHost(box)
    private let views = UIView()
    private var folder: URL!
    private var store: HistoryStore!
    private var model: KeyboardModel!
    private var before: AppSettings!

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        before = .load(from: defaults)
        MadeUpAnswers.wait = 0.4
        MadeUpAnswers.answer = nil
        folder = FileManager.default.temporaryDirectory.appending(path: "closed-\(UUID().uuidString)")
        store = HistoryStore(directory: folder)
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first)
        window.addSubview(views)
        model = await keyboard()
        open()
    }

    override func tearDown() async throws {
        MadeUpAnswers.wait = 0.05
        MadeUpAnswers.answer = nil
        MadeUpAnswers.isOffline = false
        model?.willDisappear()
        before?.save(to: defaults)
        views.removeFromSuperview()
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private var defaults: UserDefaults { UserDefaults.appGroup ?? .standard }

    private func keyboard() async -> KeyboardModel {
        let recorder = WebAudioRecorder(hostView: views), scripts = recorder.webView.configuration.userContentController
        scripts.removeAllUserScripts()
        scripts.addUserScript(WKUserScript(source: """
        navigator.mediaDevices.getUserMedia = async () => {
            const audio = new AudioContext(), sound = audio.createOscillator(), out = audio.createMediaStreamDestination();
            sound.connect(out); sound.start(); return out.stream;
        };
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        await recorder.prepare()
        let model = KeyboardModel(recorder: recorder, history: store)
        model.host = host
        return model
    }

    /// Without the microphone it would ask for it, and show nothing else.
    private func open() {
        if let place = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID) { try? SetupStatus(micGranted: true).merged(into: place) }
        model.willAppear()
    }

    /// Until OpenAI has been asked, and is thinking.
    private func dictate() async throws {
        model.tapMic()
        for _ in 0..<80 where !model.isListening { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(model.isListening)
        try await Task.sleep(for: .seconds(1.2))
        // The first time, the sound comes later than the recorder.
        for _ in 0..<80 where recorded < 4_000 { try await Task.sleep(for: .milliseconds(100)) }
        let asked = MadeUpAnswers.asked
        model.tapMic()
        for _ in 0..<500 where MadeUpAnswers.asked == asked { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.mic, .processing)
    }

    private var recorded: Int {
        store.all().first.flatMap { try? Data(contentsOf: store.audioURL(for: $0.id)).count } ?? 0
    }

    private func finish(_ model: KeyboardModel) async throws {
        for _ in 0..<500 where model.mic == .processing { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotEqual(model.mic, .processing)
    }

    private func closeWhileItWrites() async throws {
        try await dictate()
        model.willDisappear()
        try await finish(model)
        XCTAssertEqual(model.mic, .idle)
    }

    func testItSaysThatItIsInHistory() async throws {
        try await closeWhileItWrites()
        XCTAssertEqual(store.all().map(\.status), [.done])
        open()
        XCTAssertEqual(model.mic, .error(Strings.Message.savedToHistory))
        XCTAssertEqual(box.before, "", "Never typed later")
        for _ in 0..<400 where model.mic != .idle { try await Task.sleep(for: .milliseconds(10)) }
        model.willDisappear()
        open()
        XCTAssertEqual(model.mic, .idle, "It is said once")
    }

    /// The keys work while it writes, so delete may still be held when the message comes.
    func testAHeldDeleteStopsWhenTheMessageComes() async throws {
        box.before = "one two three"
        try await dictate()
        model.backspacePressBegan()
        try await finish(model)
        let typed = box.before
        XCTAssertFalse(typed.isEmpty)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(box.before, typed)
        model.backspacePressEnded()
    }

    func testItSaysWhatWentWrong() async throws {
        MadeUpAnswers.isOffline = true
        try await closeWhileItWrites()
        XCTAssertEqual(store.all().map(\.status), [.transcribeFailed])
        open()
        XCTAssertEqual(model.mic, .error(Strings.Message.offlineSaved))
    }

    /// iOS makes a new keyboard each time, also while the old one still writes.
    func testTheNextKeyboardSaysIt() async throws {
        try await dictate()
        model.willDisappear()
        let old = model!
        model = await keyboard()
        open()
        try await finish(old)
        XCTAssertEqual(model.mic, .error(Strings.Message.savedToHistory))
        XCTAssertEqual(old.mic, .idle)
        XCTAssertEqual(box.before, "")
    }

    func testWithHistoryOffNothingIsKeptWhenNothingWasHeard() async throws {
        var settings = AppSettings.load(from: defaults)
        settings.keepsHistory = false
        settings.save(to: defaults)
        MadeUpAnswers.answer = ""
        try await closeWhileItWrites()
        XCTAssertEqual(store.all().count, 0)
        open()
        XCTAssertEqual(model.mic, .error(Strings.Message.nothingHeard))
    }
}
