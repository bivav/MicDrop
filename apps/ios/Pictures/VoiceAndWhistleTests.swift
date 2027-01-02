import AVFoundation
import DictationCore
import UIKit
import WebKit
import XCTest

/// All of it as on an iPhone: the page that records, and Apple's own ear. Only the microphone is replaced: it plays a voice of iOS and a
/// tone like a whistle.
@MainActor final class VoiceAndWhistleTests: XCTestCase {
    private let box = PretendBox(), views = UIView()
    private lazy var host = PretendHost(box)
    private var before: AppSettings!

    private var defaults: UserDefaults { UserDefaults.appGroup ?? .standard }

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        before = .load(from: defaults)
        MadeUpAnswers.answer = "I'll be there."
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first)
        window.addSubview(views)
    }

    override func tearDown() async throws {
        MadeUpAnswers.answer = nil
        before?.save(to: defaults)
        views.removeFromSuperview()
    }

    func testAVoiceIsWrittenAndAWhistlePressesReturn() async throws {
        let voice = try await Self.voice("I'll be there in ten minutes, and then we can go.")
        try XCTSkipIf(voice.sound.count < 20_000, "This simulator has no voice")
        if let place = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID) { try? SetupStatus(micGranted: true).merged(into: place) }
        AppSettings(style: .raw, listensByItself: true, whistlePressesReturn: true).save(to: defaults)
        box.sendsWithReturn = true
        let folder = FileManager.default.temporaryDirectory.appending(path: "voice-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = WebAudioRecorder(hostView: views), store = HistoryStore(directory: folder)
        recorder.webView.configuration.userContentController.addUserScript(WKUserScript(source: Self.microphone(voice), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let model = KeyboardModel(recorder: recorder, history: store)
        model.host = host
        model.othersPlay = { false }
        model.willAppear()
        model.didAppear()
        defer { model.willDisappear() }
        try await wait(15) { model.ownListening == .quiet }
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(model.ownListening, .quiet, "Nobody talks yet")

        func play(_ what: String) async throws { _ = try await recorder.webView.callAsyncJavaScript("window.\(what)();", arguments: [:], in: nil, contentWorld: .page) }
        try await play("talk")
        try await wait(3) { model.ownListening == .talking }
        try await wait(8) { self.box.before == "I'll be there" }
        XCTAssertEqual(model.ownListening, .quiet)
        let said = try XCTUnwrap(store.all().first)
        XCTAssertGreaterThan(said.duration, 2, "All of it, and the moment before it was noticed")
        try await play("whistle")
        try await wait(3) { self.box.sent == ["I'll be there"] }
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(box.sent, ["I'll be there"])
        XCTAssertEqual(store.all().count, 1, "A whistle is no sentence")
    }

    private func wait(_ seconds: Double, for done: () -> Bool, line: UInt = #line) async throws {
        for _ in 0..<Int(seconds * 50) where !done() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(done(), line: line)
    }

    private struct Voice { var sound = Data(), rate = 0.0 }

    private static func voice(_ text: String) async throws -> Voice {
        let speaker = AVSpeechSynthesizer(), words = AVSpeechUtterance(string: text)
        words.voice = AVSpeechSynthesisVoice(language: "en-US")
        let (pieces, tell) = AsyncStream.makeStream(of: Voice.self)
        speaker.write(words) { buffer in
            guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return tell.finish() }
            let count = Int(buffer.frameLength)
            var samples: [Int16] = []
            if let some = buffer.int16ChannelData?[0] { samples = Array(UnsafeBufferPointer(start: some, count: count)) }
            if let some = buffer.floatChannelData?[0] { samples = (0..<count).map { Int16(max(-1, min(1, some[$0])) * 32767) } }
            tell.yield(Voice(sound: samples.withUnsafeBytes { Data($0) }, rate: buffer.format.sampleRate))
        }
        let limit = Task { try await Task.sleep(for: .seconds(8)); tell.finish() }
        defer { limit.cancel() }
        var all = Voice()
        for await piece in pieces { all.sound += piece.sound; all.rate = piece.rate }
        return all
    }

    /// A quiet room, until `talk()` or `whistle()`.
    private static func microphone(_ voice: Voice) -> String {
        """
        navigator.mediaDevices.getUserMedia = async () => {
            const audio = new AudioContext(), out = audio.createMediaStreamDestination();
            const play = (samples, rate, loops) => {
                const buffer = audio.createBuffer(1, samples.length, rate), source = audio.createBufferSource();
                buffer.copyToChannel(samples, 0);
                source.buffer = buffer; source.loop = loops; source.connect(out); source.start();
            };
            play(Float32Array.from({ length: 48000 }, () => (Math.random() - 0.5) * 0.004), 48000, true);
            window.talk = () => {
                const bytes = Uint8Array.from(atob("\(voice.sound.base64EncodedString())"), c => c.charCodeAt(0));
                play(Float32Array.from(new Int16Array(bytes.buffer), s => s / 32768), \(voice.rate), false);
            };
            window.whistle = () => play(Float32Array.from({ length: 38400 }, (_, i) =>
                0.3 * Math.sin(2 * Math.PI * 1500 * i / 48000 + 12 * Math.sin(2 * Math.PI * 3 * i / 48000))), 48000, false);
            await audio.resume();
            return out.stream;
        };
        """
    }
}
