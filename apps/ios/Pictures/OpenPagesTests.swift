import DictationCore
import SwiftUI
import XCTest
@testable import MicDrop

/// The app's pages while they are open: what the keyboard saves meanwhile, and a new text with several lines.
@MainActor
final class OpenPagesTests: XCTestCase {
    private func show(_ view: some View) async throws -> UIWindow {
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(0.8))
        return window
    }

    /// The keyboard has a store of its own for the same folder.
    func testHistoryShowsWhatTheKeyboardSavesMeanwhile() async throws {
        let keyboard = try XCTUnwrap(HistoryStore.shared(), "sign the app to run locally, so it has its App Group"), model = AppModel()
        try keyboard.clear()
        let window = try await show(HistoryView().environment(model))
        defer { window.isHidden = true; try? keyboard.clear() }
        XCTAssertTrue(model.records.isEmpty)
        var said = try keyboard.begin(mimeType: "audio/mp4", rawMode: false)
        (said.status, said.cleaned) = (.done, "On my way")
        try keyboard.update(said)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(model.records.map(\.text), ["On my way"])
        try keyboard.delete(id: said.id)
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(model.records.isEmpty)
    }

    func testANewTextKeepsItsLines() async throws {
        var saved: [String] = []
        let window = try await show(NewText { saved = [$0, $1] })
        defer { window.isHidden = true }
        let save = try XCTUnwrap(Self.button(Strings.Clipboard.save, in: window))
        XCTAssertTrue(save.accessibilityTraits.contains(.notEnabled), "Nothing to save yet")
        let field = try XCTUnwrap(Self.field(in: window))
        let wasHigh = field.bounds.height
        UIPasteboard.general.string = "Best,\nBibek"
        field.paste(nil)
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertGreaterThan(field.bounds.height, wasHigh * 1.5, "It grows with the text")
        try Self.pressLast(in: XCTUnwrap(Self.bar(in: window)))
        XCTAssertEqual(saved, ["Best,\nBibek", ""])
    }

    private static func bar(in view: UIView) -> UINavigationBar? {
        view as? UINavigationBar ?? view.subviews.lazy.compactMap { bar(in: $0) }.first
    }

    /// The button at the end of the bar: iOS doesn't let a test press it as VoiceOver does.
    private static func pressLast(in bar: UINavigationBar) throws {
        let item = try XCTUnwrap(bar.topItem?.trailingItemGroups.last?.barButtonItems.last)
        XCTAssertTrue(item.isEnabled)
        if let action = item.primaryAction { action.performWithSender(item, target: nil) }
        else { XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(item.action), to: item.target, from: item, for: nil)) }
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
