import DictationCore
import SwiftUI
import XCTest

/// The language dictations are written in, behind the three dots of the bar. What a dictation then becomes: `RecorderTests`.
@MainActor
final class LanguageMenuTests: XCTestCase {
    private var box: PretendBox!
    private var host: PretendHost!
    private var model: KeyboardModel!
    private var before: AppSettings!

    private var saved: AppSettings { AppSettings.load(from: UserDefaults.appGroup ?? .standard) }

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        before = saved
        choose(nil)
        box = PretendBox()
        host = PretendHost(box)
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        model.host = host
        model.willAppear()
        model.mic = .idle
    }

    override func tearDown() async throws {
        model?.willDisappear()
        before?.save(to: UserDefaults.appGroup ?? .standard)
    }

    /// As Settings does it.
    private func choose(_ language: WritingLanguage?) {
        var settings = saved
        settings.writesIn = language
        settings.save(to: UserDefaults.appGroup ?? .standard)
    }

    func testItIsBelowTheRestAndSaysWhatIsChosen() async throws {
        model.openMenu()
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        window.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.totalHeight)
        window.rootViewController = UIHostingController(rootView: BarMenu(model: model, onClosed: {}).ignoresSafeArea())
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(0.8))

        let row = try XCTUnwrap(Self.button(Strings.Settings.writesIn, in: window))
        let redo = try XCTUnwrap(Self.button(Strings.Strip.redo, in: window))
        XCTAssertGreaterThan(row.accessibilityFrame.minY, redo.accessibilityFrame.midY)
        XCTAssertEqual(row.accessibilityValue, Strings.Settings.spokenLanguage)
        XCTAssertFalse(row.accessibilityTraits.contains(.notEnabled))
        let place = BarMenu.open(in: 393)
        XCTAssertTrue(place.insetBy(dx: -1, dy: -1).contains(row.accessibilityFrame), "\(row.accessibilityFrame) is not in \(place)")
        XCTAssertLessThan(place.maxY, KeyboardTheme.totalHeight, "iOS cuts off what is outside the keyboard")
        XCTAssertFalse(LanguageButton().isAccessibilityElement, "VoiceOver would find a button without a name")

        model.write(in: .romanizedNepali)
        try await Task.sleep(for: .seconds(0.4))
        model.openMenu()
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertEqual(Self.button(Strings.Settings.writesIn, in: window)?.accessibilityValue, Strings.Language.romanizedNepali)
    }

    /// It is iOS's own: what is in it, and what is ticked.
    func testTheMenuTicksWhatIsChosen() {
        for chosen in WritingLanguage.allCases.map(Optional.some) + [nil] {
            let actions = LanguageButton.menu(chosen: chosen) { _ in }.children.compactMap { $0 as? UIAction }
            XCTAssertEqual(actions.map(\.title), [Strings.Settings.spokenLanguage] + WritingLanguage.allCases.map(\.title))
            XCTAssertEqual(actions.filter { $0.state == .on }.map(\.title), [LanguageButton.name(of: chosen)])
        }
    }

    func testAChoiceIsKeptAndClosesTheMenu() {
        let others = saved
        for language in WritingLanguage.allCases.map(Optional.some) + [nil] {
            model.openMenu()
            XCTAssertTrue(model.isMenuOpen)
            model.write(in: language)
            XCTAssertFalse(model.isMenuOpen)
            XCTAssertEqual(model.writesIn, language)
            XCTAssertEqual(saved.writesIn, language)
        }
        XCTAssertEqual(saved, others, "Nothing else is changed")
    }

    func testItIsWhatSettingsSays() {
        model.willDisappear()
        choose(.kannada)
        model.willAppear()
        XCTAssertEqual(model.writesIn, .kannada)
    }

    /// As VoiceOver finds it.
    private static func button(_ label: String, in thing: NSObject) -> NSObject? {
        if thing.accessibilityLabel == label { return thing }
        let inside = (thing.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((thing as? UIView)?.subviews ?? [])
        return inside.lazy.compactMap { button(label, in: $0) }.first
    }
}
