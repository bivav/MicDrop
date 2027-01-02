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

    /// For listening by itself: nothing is recorded, and it says when somebody else takes the microphone.
    func testItOnlyPassesTheSoundOn() async throws {
        microphone(tone.replacingOccurrences(of: "return out.stream", with: "window.track = out.stream.getAudioTracks()[0]; return out.stream"))
        recorder.webView.reload()
        try await Task.sleep(for: .seconds(1))
        let heard = expectation(description: "The sound"), taken = expectation(description: "Somebody else has it")
        heard.assertForOverFulfill = false
        recorder.onSound = { if $0.contains(where: { $0 != 0 }) { heard.fulfill() } }
        recorder.onChunk = { _ in XCTFail("Nothing is recorded") }
        recorder.onFailure = { taken.fulfill() }
        try await recorder.listen(clean: false)
        await fulfillment(of: [heard], timeout: 5)
        try await Task.sleep(for: .seconds(1.2))
        _ = try await recorder.webView.callAsyncJavaScript("window.track.dispatchEvent(new Event('ended'));", arguments: [:], in: nil, contentWorld: .page)
        await fulfillment(of: [taken], timeout: 2)
        _ = try await recorder.stop()
        let state = try await recorder.webView.callAsyncJavaScript("return window.track.readyState;", arguments: [:], in: nil, contentWorld: .page)
        XCTAssertEqual(state as? String, "ended", "The microphone is off")
        recorder.onChunk = nil
        try await recorder.start()
        _ = try await recorder.stop()
    }

    /// iOS can pause what measures it, for a sound or a call, while the recording goes on. The wave would lie flat until the end.
    func testItGoesOnMeasuringAfterIOSPausedThat() async throws {
        recorder.webView.configuration.userContentController.addUserScript(WKUserScript(source: """
        const Real = AudioContext; window.all = [];
        window.AudioContext = class extends Real { constructor(...how) { super(...how); window.all.push(this); } };
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        recorder.webView.reload()
        try await Task.sleep(for: .seconds(1))
        var gaps = 0
        recorder.onGap = { gaps += 1 }
        try await recorder.start(withSound: true)
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(gaps, 0)
        _ = try await recorder.webView.callAsyncJavaScript("await window.all[1].suspend();", arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(for: .seconds(0.7))
        let state = try await recorder.webView.callAsyncJavaScript("return window.all[1].state;", arguments: [:], in: nil, contentWorld: .page)
        XCTAssertEqual(state as? String, "running")
        XCTAssertEqual(gaps, 1)
        _ = try await recorder.stop()
    }

    /// What measures it can run and still hear nothing, while the recording is fine: WebKit does that after it was in the background
    /// (webkit.org/b/291892). Going on doesn't help then, only a new one.
    func testItMeasuresAnewWhenItHearsNothing() async throws {
        recorder.webView.configuration.userContentController.addUserScript(WKUserScript(source: """
        const Real = AudioContext; let made = 0;
        window.AudioContext = class extends Real {
          createMediaStreamSource(stream) { return made++ ? super.createMediaStreamSource(stream) : this.createGain(); }
        };
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        recorder.webView.reload()
        try await Task.sleep(for: .seconds(1))
        let heard = expectation(description: "How loud it is"), sound = expectation(description: "The sound itself")
        heard.assertForOverFulfill = false
        sound.assertForOverFulfill = false
        var gaps = 0
        recorder.onLevel = { if $0 > 0.01 { heard.fulfill() } }
        recorder.onSound = { if $0.contains(where: { $0 != 0 }) { sound.fulfill() } }
        recorder.onGap = { gaps += 1 }
        try await recorder.start(withSound: true)
        await fulfillment(of: [heard, sound], timeout: 4)
        XCTAssertEqual(gaps, 1, "What was said before is missing in the sound")
        let long = try await recorder.stop()
        XCTAssertGreaterThan(long, 0.5, "The recording goes on meanwhile")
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

    /// From the choice in Settings to the text in the box, for every style and a held mic, and right after the choice was changed, with
    /// the keyboard still open.
    func testWhatIsSaidIsTypedInTheChosenLanguage() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        MadeUpAnswers.wait = 0.05
        let defaults = UserDefaults.appGroup ?? .standard, earlier = AppSettings.load(from: defaults)
        let folder = FileManager.default.temporaryDirectory.appending(path: "recorder-\(UUID().uuidString)")
        let box = PretendBox(), host = PretendHost(box)
        let model = KeyboardModel(recorder: recorder, history: HistoryStore(directory: folder))
        model.host = host
        model.willAppear()
        model.mic = .idle // without a key it asks for one
        defer {
            model.willDisappear()
            earlier.save(to: defaults)
            try? FileManager.default.removeItem(at: folder)
        }
        for (language, style, isHeld) in [(WritingLanguage.english, WritingStyle.raw, false), (.kannada, .raw, false), (.punjabi, .balanced, false),
                                          (.japanese, .polish, false), (.hinglish, .balanced, true), (.romanizedNepali, .balanced, false), (nil, .raw, false)] {
            // As the app does it
            let old = AppSettings.load(from: defaults)
            var new = old
            new.writesIn = language
            new.typesRawLive = true
            old.taking(from: old, to: new).save(to: defaults)
            model.setStyle(style)
            box.before = ""
            MadeUpAnswers.question = ""
            isHeld ? model.longPressMic() : model.tapMic()
            for _ in 0..<80 { if case .recording = model.mic { break }; try await Task.sleep(for: .milliseconds(100)) }
            try await Task.sleep(for: .seconds(1.2))
            model.tapMic()
            for _ in 0..<60 where model.restyle == nil { try await Task.sleep(for: .milliseconds(100)) }
            let name = "\(language.map(\.title) ?? "as it was said"), \(style)\(isHeld ? ", held" : "")"
            let written = language.flatMap { TryOut.translated[$0.title.uppercased()] } ?? TryOut.spoken
            XCTAssertEqual(box.before, style == .raw || isHeld ? RawText.write(written) : written, name)
            XCTAssertEqual(MadeUpAnswers.question.contains("Editing level: RAW"), language != nil && (style == .raw || isHeld), name)
            XCTAssertEqual(model.restyle?.way, isHeld ? .raw : style, name)
            model.closeStyles()
            for _ in 0..<30 where model.mic != .idle { try await Task.sleep(for: .milliseconds(100)) }
        }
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
