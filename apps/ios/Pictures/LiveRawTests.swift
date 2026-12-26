import DictationCore
import UIKit
import XCTest

/// Raw is typed while it is said, with a pretend box and a line that says what the test wants. The line itself: `LiveLineTests`.
@MainActor
final class LiveRawTests: XCTestCase {
    private final class PretendLine: LiveLine, @unchecked Sendable {
        @MainActor var onText: (@MainActor (String) -> Void)?
        var end: (text: String, isWhole: Bool) = ("", false)
        func open() {}
        func add(_ sound: Data) {}
        func finish() async -> (text: String, isWhole: Bool) { end }
        func close() {}
    }

    private var line: PretendLine!
    private var box: PretendBox!
    private var host: PretendHost!
    private var model: KeyboardModel!
    private var live: LiveTyping!

    override func setUp() async throws {
        line = PretendLine()
        box = PretendBox()
        host = PretendHost(box)
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        model.host = host
        model.setStyle(.polish)
        model.willAppear()
        model.mic = .idle
        live = LiveTyping(line: line, field: box.documentIdentifier, box: { [box] in box })
    }

    override func tearDown() async throws {
        model.setStyle(.polish)
        model.willDisappear()
    }

    private func say(_ pieces: String...) -> [String] {
        var all = ""
        return pieces.map { all += $0; line.onText?(all); return box.before }
    }

    func testWordsGoInWhileTheyAreSaid() {
        box.before = "Hi Ram."
        XCTAssertEqual(say("um ", "so ", "let's"), ["Hi Ram. um", "Hi Ram. um so", "Hi Ram. um so let's"])
        XCTAssertEqual(live.typed, " um so let's")
    }

    func testAVowelSignThatComesLaterIsTypedToo() {
        XCTAssertEqual(say("क", "ी ", "मीटिंग").last, "की मीटिंग")
    }

    func testNothingIsTypedInAnotherBoxOrOverASelection() {
        _ = say("um")
        box.documentIdentifier = UUID()
        line.onText?("um so")
        XCTAssertEqual(box.before, "um")
    }

    func testTheEndIsPutRight() async {
        // All of it was heard, the last words after the tap
        _ = say("um ", "so")
        let inserted = await model.settle(live, as: "um so let's meet")
        XCTAssertEqual(box.before, "um so let's meet")
        XCTAssertEqual(inserted, "um so let's meet")
    }

    func testTheRecordingReplacesTheWordsOfABrokenLine() async {
        box.before = "Hi Ram."
        _ = say("um ", "sew")
        line.end = ("um sew", false)
        let heard = await live.finish()
        XCTAssertNil(heard)
        let inserted = await model.settle(live, as: "um so let's meet")
        XCTAssertEqual(box.before, "Hi Ram. um so let's meet")
        XCTAssertEqual(inserted, " um so let's meet")
    }

    /// ✕ while the last words are put right: whenever it comes, nothing of the dictation stays.
    func testACancelledEndTakesEverythingBack() async {
        for wait in [0, 15, 45, 80, 150] {
            box.before = "Hi Ram."
            live = LiveTyping(line: line, field: box.documentIdentifier, box: { [box] in box })
            _ = say("um ", "sew")
            model.live = live
            model.mic = .processing
            let end = Task { await model.settle(live, as: "um so let's meet") }
            try? await Task.sleep(for: .milliseconds(wait))
            model.cancelDictation()
            _ = await end.value
            for _ in 0..<100 where box.before != "Hi Ram." { try? await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(box.before, "Hi Ram.", "After \(wait) ms")
            try? await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(box.before, "Hi Ram.", "After \(wait) ms, a moment later")
        }
    }

    /// The star steps the cursor through the text to read it: a word would land in the middle.
    func testNothingIsTypedWhileTheMessageIsRead() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        box.before = "one line\nanother line\nand the last one"
        box.showsOneLine = true
        model.textDidChange()
        model.openStyles()
        model.choose(.polish)
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertNil(model.liveBox(model.session))
        for _ in 0..<300 where model.restyle?.isWorking == true { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(model.liveBox(model.session))
    }

    func testWhatWasTypedBetweenIsLeftAlone() async {
        _ = say("um ", "so")
        box.before += "x"
        let inserted = await model.settle(live, as: "um so let's meet")
        XCTAssertNil(inserted)
        XCTAssertEqual(box.before, "um sox")
    }

    /// Raw, chosen after a dictation or on the pill, is also how the next one is typed.
    func testRawStaysOnForTheNextDictation() async {
        box.before = "Send it"
        model.setStyle(.polish)
        model.offerRestyle(inserted: "Send it", raw: "um send it", as: .polish)
        model.choose(.raw)
        XCTAssertEqual(model.style, .raw)
        for _ in 0..<100 where model.restyle?.isWorking == true { try? await Task.sleep(for: .milliseconds(10)) }
        model.choose(.polish)
        XCTAssertEqual(model.style, .polish)

        model.nextStyle()
        XCTAssertEqual(model.style, .raw)
        model.setStyle(.polish)
    }
}
