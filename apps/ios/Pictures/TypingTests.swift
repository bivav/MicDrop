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
}
