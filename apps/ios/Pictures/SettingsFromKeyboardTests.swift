import DictationCore
import SwiftUI
import XCTest
@testable import MicDrop

/// The last row behind the three dots opens the app's Settings.
@MainActor
final class SettingsFromKeyboardTests: XCTestCase {
    private let address = URL(string: (Bundle.main.bundleIdentifier ?? "") + "://settings")!
    private var opened: [URL] = []

    private func show(_ view: some View, height: CGFloat? = nil) async throws -> UIWindow {
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        if let height { window.frame = CGRect(x: 0, y: 0, width: 393, height: height) }
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        try await Task.sleep(for: .seconds(0.8))
        return window
    }

    private func menu(hasFullAccess: Bool = true) async throws -> (KeyboardModel, UIWindow, PretendHost) {
        let host = PretendHost(PretendBox()), model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        host.hasFullAccess = hasFullAccess
        model.host = host
        model.willAppear()
        model.mic = .idle
        model.openMenu()
        let open = OpenURLAction { [weak self] url in
            self?.opened.append(url)
            return .handled
        }
        return (model, try await show(BarMenu(model: model, onClosed: {}).ignoresSafeArea().environment(\.openURL, open), height: KeyboardTheme.totalHeight), host)
    }

    func testItIsTheLastRowAndOpensSettings() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        let (model, window, host) = try await menu()
        defer { window.isHidden = true; model.willDisappear(); _ = host }
        let row = try XCTUnwrap(Self.element(Strings.Strip.settings, in: window)), language = try XCTUnwrap(Self.element(Strings.Settings.writesIn, in: window))
        XCTAssertGreaterThanOrEqual(row.accessibilityFrame.minY, language.accessibilityFrame.maxY - 1)
        XCTAssertFalse(row.accessibilityTraits.contains(.notEnabled))
        let place = BarMenu.open(in: 393)
        XCTAssertTrue(place.insetBy(dx: -1, dy: -1).contains(row.accessibilityFrame), "\(row.accessibilityFrame) is not in \(place)")
        XCTAssertLessThan(place.maxY, KeyboardTheme.totalHeight, "iOS cuts off what is outside the keyboard")
        XCTAssertTrue(row.accessibilityActivate())
        XCTAssertEqual(opened, [address])
        XCTAssertFalse(model.isMenuOpen)
    }

    /// iOS doesn't let it open anything then.
    func testItIsDimmedWithoutFullAccess() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        let (model, window, host) = try await menu(hasFullAccess: false)
        defer { window.isHidden = true; model.willDisappear(); _ = host }
        XCTAssertTrue(try XCTUnwrap(Self.element(Strings.Strip.settings, in: window)).accessibilityTraits.contains(.notEnabled))
    }

    /// The real app, which runs these tests: it begins on Home.
    func testTheAppOpensOnSettings() async throws {
        let app = try XCTUnwrap((UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first { $0.windowLevel == .normal })
        let bar = try XCTUnwrap(Self.view(UITabBar.self, in: app))
        XCTAssertNotEqual(bar.selectedItem?.title, Strings.Settings.title)
        let isOpened = await UIApplication.shared.open(address)
        XCTAssertTrue(isOpened)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(bar.selectedItem?.title, Strings.Settings.title)
    }

    @Observable final class Asked { var times = 0 }
    private struct Page: View {
        let asked: Asked
        var body: some View { SettingsView(showsDictionary: true, asked: asked.times) }
    }

    func testTheDictionaryGivesWay() async throws {
        let asked = Asked(), window = try await show(Page(asked: asked).environment(AppModel()))
        defer { window.isHidden = true }
        let bar = try XCTUnwrap(Self.view(UINavigationBar.self, in: window))
        XCTAssertEqual(bar.topItem?.title, Strings.Dictionary.title)
        asked.times += 1
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(bar.topItem?.title, Strings.Settings.title)
    }

    private static func view<V: UIView>(_ kind: V.Type, in view: UIView) -> V? {
        view as? V ?? view.subviews.lazy.compactMap { self.view(kind, in: $0) }.first
    }

    /// As VoiceOver finds it.
    private static func element(_ label: String, in thing: NSObject) -> NSObject? {
        if thing.accessibilityLabel == label { return thing }
        let inside = (thing.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((thing as? UIView)?.subviews ?? [])
        return inside.lazy.compactMap { element(label, in: $0) }.first
    }
}
