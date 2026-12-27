import DictationCore
import WebKit
import XCTest

/// While the keyboard sleeps, iOS can freeze what records. The next dictation starts all the same.
@MainActor final class RecorderTests: XCTestCase {
    private let host = UIView()
    private lazy var recorder = WebAudioRecorder(hostView: host)

    /// Instead of the microphone: a tone, or what never comes.
    private func microphone(_ source: String) {
        let scripts = recorder.webView.configuration.userContentController
        scripts.removeAllUserScripts()
        scripts.addUserScript(WKUserScript(source: "navigator.mediaDevices.getUserMedia = async () => { \(source) };", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    private let tone = """
    const audio = new AudioContext(), sound = audio.createOscillator(), out = audio.createMediaStreamDestination();
    sound.connect(out); sound.start(); return out.stream;
    """

    override func setUp() async throws {
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first)
        window.addSubview(host)
        microphone(tone)
        await recorder.prepare()
    }

    override func tearDown() async throws { host.removeFromSuperview() }

    func testItRecordsAndStaysAsItIs() async throws {
        let page = recorder.webView
        let heard = expectation(description: "How loud it is")
        heard.assertForOverFulfill = false
        recorder.onLevel = { _ in heard.fulfill() }
        try await recorder.start()
        await fulfillment(of: [heard], timeout: 5)
        await recorder.prepare() // the keyboard comes back: what was said is still on its way
        let long = try await recorder.stop()
        XCTAssertGreaterThan(long, 0)
        await recorder.prepare()
        XCTAssertIdentical(recorder.webView, page)
    }

    /// iOS can pause what measures it, for a sound or a call, while the recording goes on. The wave would lie flat until the end.
    func testItGoesOnMeasuringAfterIOSPausedThat() async throws {
        recorder.webView.configuration.userContentController.addUserScript(WKUserScript(source: """
        const Real = AudioContext; window.all = [];
        window.AudioContext = class extends Real { constructor(...how) { super(...how); window.all.push(this); } };
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        recorder.webView.reload()
        try await Task.sleep(for: .seconds(1))
        try await recorder.start()
        try await Task.sleep(for: .seconds(0.5))
        _ = try await recorder.webView.callAsyncJavaScript("await window.all[1].suspend();", arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(for: .seconds(0.7))
        let state = try await recorder.webView.callAsyncJavaScript("return window.all[1].state;", arguments: [:], in: nil, contentWorld: .page)
        XCTAssertEqual(state as? String, "running")
        _ = try await recorder.stop()
    }

    func testAFrozenRecorderIsReplaced() async throws {
        let frozen = recorder.webView
        frozen.evaluateJavaScript("for (;;) {}") { _, _ in }
        let heard = expectation(description: "How loud it is")
        heard.assertForOverFulfill = false
        recorder.onLevel = { _ in heard.fulfill() }
        try await recorder.start()
        await fulfillment(of: [heard], timeout: 5)
        XCTAssertNotIdentical(recorder.webView, frozen)
        XCTAssertEqual(host.subviews, [recorder.webView])
        _ = try await recorder.stop()
    }

    /// The keyboard has just come back and looks after it, and the mic is tapped at once.
    func testItIsReplacedOnlyOnce() async throws {
        let frozen = recorder.webView
        frozen.evaluateJavaScript("for (;;) {}") { _, _ in }
        let looking = Task { await recorder.prepare() }
        try await Task.sleep(for: .milliseconds(300))
        let start = Task { try await recorder.start() }
        await looking.value
        let new = recorder.webView
        XCTAssertNotIdentical(new, frozen)
        try await start.value
        XCTAssertIdentical(recorder.webView, new)
        _ = try await recorder.stop()
    }

    /// The page answers, the microphone doesn't.
    func testAMicrophoneThatNeverComesIsAskedForOnceMore() async throws {
        microphone("return new Promise(() => {});")
        recorder.webView.reload()
        try await Task.sleep(for: .seconds(1))
        microphone(tone)
        try await recorder.start()
        _ = try await recorder.stop()
    }

    func testItSaysSoWhenThereIsNoMicrophoneAtAll() async throws {
        microphone("return new Promise(() => {});")
        recorder.webView.reload()
        try await Task.sleep(for: .seconds(1))
        do {
            try await recorder.start()
            XCTFail("It can't have started")
        } catch RecorderError.micUnavailable {}
    }

    /// Its stop never ended either.
    func testItRecordsAgainAfterItFrozeWhileRecording() async throws {
        try await recorder.start()
        recorder.webView.evaluateJavaScript("for (;;) {}") { _, _ in }
        let stop = Task { try? await recorder.stop() }
        let ended = await Deadline.wait(for: stop, timeout: .seconds(1))
        XCTAssertFalse(ended)
        try await recorder.start()
        _ = try await recorder.stop()
    }

    /// ✕ while a slow microphone starts, and the mic again: the first one is ready only when the second already records.
    func testASlowStartThatWasCancelledDoesNotStopTheNextOne() async throws {
        microphone("await new Promise(done => setTimeout(done, 4500)); " + tone)
        recorder.webView.reload()
        try await Task.sleep(for: .seconds(1))
        microphone(tone)
        let folder = FileManager.default.temporaryDirectory.appending(path: "recorder-\(UUID().uuidString)")
        let box = PretendHost(PretendBox())
        let model = KeyboardModel(recorder: recorder, history: HistoryStore(directory: folder))
        model.host = box
        model.willAppear()
        model.mic = .idle // without a key it asks for one
        defer {
            model.cancelDictation()
            model.willDisappear()
            try? FileManager.default.removeItem(at: folder)
        }
        model.tapMic()
        try await Task.sleep(for: .milliseconds(500))
        model.cancelDictation()
        model.tapMic()
        for _ in 0..<80 where model.isStarting { try await Task.sleep(for: .milliseconds(100)) }
        guard case .recording = model.mic else { return XCTFail("It doesn't record") }
        try await Task.sleep(for: .seconds(2))
        let long = try? await recorder.stop()
        XCTAssertGreaterThan(long ?? 0, 1.5, "It recorded until now")
    }
}
