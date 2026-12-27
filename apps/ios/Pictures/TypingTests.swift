import DictationCore
import UIKit
import XCTest

/// Which keys a box opens on, with a pretend text box.
@MainActor
final class TypingTests: XCTestCase {
    private let host = PretendHost(PretendBox())
    private lazy var model = {
        let model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        model.host = host
        return model
    }()

    private func go(_ type: UIKeyboardType) {
        host.box = PretendBox()
        host.box.keyboardType = type
        model.textDidChange()
    }

    func testABoxForNumbersOpensOnTheNumbers() {
        for type in [UIKeyboardType.numberPad, .decimalPad, .asciiCapableNumberPad, .phonePad, .numbersAndPunctuation] {
            host.box.keyboardType = type
            model.willAppear()
            XCTAssertEqual(model.page, 1)
            model.willDisappear()
        }
        host.box.keyboardType = .default
        model.willAppear()
        XCTAssertEqual(model.page, 0)
        model.willDisappear()
    }

    func testTheNextBoxOpensOnItsOwnKeys() {
        model.willAppear()
        go(.numberPad)
        XCTAssertEqual(model.page, 1)
        go(.default)
        XCTAssertEqual(model.page, 0)
        model.willDisappear()
    }

    /// iOS says that the text changed after every key.
    func testThePageStaysWhereTheUserPutIt() {
        model.willAppear()
        go(.numberPad)
        model.showPage(0)
        model.type("a")
        model.textDidChange()
        XCTAssertEqual(model.page, 0)
        go(.default)
        model.showPage(1)
        model.type("1")
        model.textDidChange()
        XCTAssertEqual(model.page, 1)
        model.willDisappear()
    }

    /// Some apps show the keyboard nothing after a return, though there is more.
    func testHoldingDeleteGoesOnOverEmptyLines() async throws {
        model.willAppear()
        host.box.showsNothingAfterReturn = true
        host.box.before = "one\n\n\nab"
        model.textDidChange()
        model.backspacePressBegan()
        for _ in 0..<400 where !host.box.before.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        model.backspacePressEnded()
        XCTAssertEqual(host.box.before, "")
        model.willDisappear()
    }

    /// At the start of the text, it can't tell that from an empty line at once.
    func testHoldingDeleteStopsAtTheStart() async throws {
        model.willAppear()
        host.box.before = "ab"
        host.box.after = "more"
        model.textDidChange()
        model.backspacePressBegan()
        try await Task.sleep(for: .seconds(3))
        let deletes = host.box.deletes
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(host.box.deletes, deletes)
        XCTAssertEqual(host.box.after, "more")
        model.backspacePressEnded()
        model.willDisappear()
    }

    /// Only a dictation that is under way can't become Raw.
    func testThePillGoesRoundAllThreeWhileAMessageShows() {
        let before = model.style
        for mic in [KeyboardModel.MicState.idle, .error("Saved"), .needsSetup("Add a key")] {
            model.setStyle(.polish)
            model.mic = mic
            model.nextStyle()
            XCTAssertEqual(model.style, .raw, "\(mic)")
        }
        for mic in [KeyboardModel.MicState.recording(seconds: 1, level: 0, raw: false), .processing] {
            model.setStyle(.polish)
            model.mic = mic
            model.nextStyle()
            XCTAssertEqual(model.style, .balanced, "\(mic)")
        }
        model.mic = .idle
        model.setStyle(before)
    }
}
