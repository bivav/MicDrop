import DictationCore
import SwiftUI
import XCTest
@testable import MicDrop

/// What moves on Home: the depth when the phone is turned, and the words that change places.
@MainActor
final class HomeTests: XCTestCase {
    private func turn(_ tilt: Tilt, _ rate: SIMD2<Double>, for seconds: Double) {
        for _ in 0..<Int(seconds * 60) {
            tilt.step(rate, 1 / 60)
            tilt.show(1 / 60)
        }
    }

    /// A key that OpenAI refuses is still the next step, and Home says why. Without a connection, nobody has to wait.
    func testARefusedKeyIsStillTheNextStep() {
        let model = AppModel()
        (model.keyboardEnabled, model.micGranted, model.fullAccess, model.maskedKey) = (true, true, true, "sk-…made")
        XCTAssertNil(model.nextStep)
        for refused: DictationError in [.invalidAPIKey, .noCredit, .spendLimit, .notAllowed, .unsupportedPlace] {
            model.checked(refused)
            XCTAssertEqual(model.nextStep, .key)
            XCTAssertNotNil(model.keyMessage)
        }
        for unknown: DictationError in [.network("offline"), .timeout, .busy, .server(500)] {
            model.checked(unknown)
            XCTAssertNil(model.nextStep)
        }
        model.checked(nil)
        XCTAssertNil(model.nextStep)
        XCTAssertFalse(model.keyIsWrong)
    }

    func testThingsMoveWithThePhoneAndGoBack() {
        let tilt = Tilt()
        turn(tilt, SIMD2(1, -1), for: 0.3)
        XCTAssertGreaterThan(tilt.x, 0.3)
        XCTAssertLessThan(tilt.y, -0.3)
        turn(tilt, .zero, for: 15) // held as it is now
        XCTAssertEqual(tilt.x, 0, accuracy: 0.02)
        XCTAssertEqual(tilt.y, 0, accuracy: 0.02)
    }

    func testAFastTurnStaysWithinItsBounds() {
        let tilt = Tilt()
        turn(tilt, SIMD2(40, -40), for: 2)
        XCTAssertLessThanOrEqual(tilt.x, 1)
        XCTAssertGreaterThanOrEqual(tilt.y, -1)
        tilt.stop()
        XCTAssertEqual(tilt.x, 0)
    }

    func testEveryStyleReadsAsItsSentence() {
        for style in WritingStyle.allCases {
            let words = Sentence.words.filter { $0.orders[style] != nil }.sorted { $0.orders[style]! < $1.orders[style]! }
            XCTAssertEqual(words.compactMap { $0.texts[style] }.joined(separator: " "), Sentence.written(style))
            XCTAssertTrue(Sentence.words.allSatisfy { $0.orders[style] != nil || $0.spot != nil }, "A word left out has a place to float")
        }
    }

    /// With the keyboard open little of the page is left. The field and all that is typed in it stay in view, and the keyboard can
    /// be closed again.
    func testTheFieldIsInViewWhileWritingAndTheKeyboardCanBeClosed() async throws {
        let model = AppModel()
        (model.keyboardEnabled, model.micGranted, model.fullAccess, model.maskedKey) = (true, true, true, "sk-…made")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        for size in [CGSize(width: 402, height: 474), CGSize(width: 375, height: 350)] { // above the keyboard on a 17 Pro, and on an SE
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert
            window.frame = CGRect(origin: .zero, size: size)
            window.rootViewController = UIHostingController(rootView: HomeView().environment(model))
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            try await Task.sleep(for: .seconds(0.6))

            let field = try XCTUnwrap(Self.field(in: window))
            XCTAssertNil(Self.button(Strings.Home.hideKeyboard, in: window), "Nothing to close yet")
            field.becomeFirstResponder()
            (field as? any UITextInput)?.insertText("Hey, how are you doing? I'm not sure what's happening there")
            try await Task.sleep(for: .seconds(1))
            XCTAssertTrue(field.isFirstResponder)
            let frame = field.convert(field.bounds, to: window)
            XCTAssertGreaterThanOrEqual(frame.minY, 15, "\(size)")
            XCTAssertLessThanOrEqual(frame.maxY + 15, size.height, "\(size)")

            let close = try XCTUnwrap(Self.button(Strings.Home.hideKeyboard, in: window))
            XCTAssertTrue(close.accessibilityActivate())
            try await Task.sleep(for: .seconds(0.6))
            XCTAssertFalse(field.isFirstResponder)
        }
    }

    /// iOS first announces a keyboard that is too tall and pushes the page up for it. The page comes back, or there is a gap below
    /// where a tap does nothing.
    func testThePageComesBackAfterItWasPushedUpTooFar() async throws {
        let model = AppModel()
        (model.keyboardEnabled, model.micGranted, model.fullAccess, model.maskedKey) = (true, true, true, "sk-…made")
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.rootViewController = UIHostingController(rootView: HomeView().environment(model))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(0.6))
        let field = try XCTUnwrap(Self.field(in: window))
        let page = try XCTUnwrap(sequence(first: field, next: \.superview).dropFirst().lazy.compactMap { $0 as? UIScrollView }.first)
        field.becomeFirstResponder()
        try await Task.sleep(for: .seconds(1.5))
        let inset = page.adjustedContentInset
        XCTAssertLessThanOrEqual(page.contentSize.height, page.bounds.height - inset.top - inset.bottom + 1, "All of it fits")
        page.setContentOffset(CGPoint(x: 0, y: 28 - inset.top), animated: true)
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(page.contentOffset.y, -inset.top, accuracy: 1)
    }

    private static func field(in view: UIView) -> UIView? {
        if view is UITextView || view is UITextField { return view }
        return view.subviews.lazy.compactMap { field(in: $0) }.first
    }

    /// As VoiceOver finds it.
    private static func button(_ label: String, in thing: NSObject) -> NSObject? {
        if thing.accessibilityLabel == label { return thing }
        let inside = (thing.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((thing as? UIView)?.subviews ?? [])
        return inside.lazy.compactMap { button(label, in: $0) }.first
    }
}
