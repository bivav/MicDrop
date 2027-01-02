import DictationCore
import SwiftUI
import XCTest
@testable import MicDrop

/// The end of Settings says which build this is, so that a fault can be traced to the code it was built from.
@MainActor
final class VersionTests: XCTestCase {
    func testSettingsSayWhichBuildItIs() async throws {
        let file = try XCTUnwrap(Bundle.main.url(forResource: "commit", withExtension: "txt"), "The app doesn't know its commit")
        let commit = try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertNotNil(commit.wholeMatch(of: /[0-9a-f]{7}\+?/), "“\(commit)” is no commit")
        let version = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)

        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 1400) // all of it, without scrolling
        window.rootViewController = UIHostingController(rootView: SettingsView().environment(AppModel()))
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertTrue(Self.says(Strings.Settings.bottomBuilt(version: version, commit: commit), in: window))
    }

    /// As VoiceOver finds it.
    private static func says(_ label: String, in thing: NSObject) -> Bool {
        if thing.accessibilityLabel == label { return true }
        let inside = (thing.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((thing as? UIView)?.subviews ?? [])
        return inside.contains { says(label, in: $0) }
    }
}
