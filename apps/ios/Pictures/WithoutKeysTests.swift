import DictationCore
import SwiftUI
import XCTest

/// The keyboard without keys: only its bar, with Return and Delete in it.
@MainActor
final class WithoutKeysTests: XCTestCase {
    private var box: PretendBox!
    private var host: PretendHost!
    private var model: KeyboardModel!
    private var before: AppSettings!
    private var window: UIWindow!

    private var saved: AppSettings { AppSettings.load(from: UserDefaults.appGroup ?? .standard) }

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        before = saved
        choose(true)
        box = PretendBox()
        host = PretendHost(box)
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        model.host = host
        model.willAppear()
        model.mic = .idle
        model.setShowsGlobe(false)
        window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        model?.willDisappear()
        before?.save(to: UserDefaults.appGroup ?? .standard)
    }

    /// As Settings does it.
    private func choose(_ withoutKeys: Bool) {
        var settings = saved
        settings.withoutKeys = withoutKeys
        settings.save(to: UserDefaults.appGroup ?? .standard)
    }

    private func show(_ controller: UIViewController, width: CGFloat, height: CGFloat) async throws {
        window.frame = CGRect(x: 0, y: 0, width: width, height: height)
        window.rootViewController = controller
        window.isHidden = false
        try await Task.sleep(for: .seconds(0.6))
    }

    private func showBar(_ width: CGFloat) async throws {
        try await show(UIHostingController(rootView: MicStripView(model: model).ignoresSafeArea()), width: width, height: KeyboardTheme.bareHeight)
    }

    /// As VoiceOver finds it.
    private func button(_ label: String, in thing: NSObject? = nil) -> NSObject? {
        let thing = thing ?? window!
        if thing.accessibilityLabel == label { return thing }
        let inside = (thing.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((thing as? UIView)?.subviews ?? [])
        return inside.lazy.compactMap { self.button(label, in: $0) }.first
    }

    /// All of them are there, inside, and none lies on another.
    private func check(_ labels: [String], _ width: CGFloat, line: UInt = #line) throws {
        let places = try labels.map { try XCTUnwrap(button($0), "\($0) is missing at \(width)", line: line).accessibilityFrame }
        for (i, place) in places.enumerated() {
            XCTAssertTrue(place.minX >= 0 && place.maxX <= width && place.width > 20, "\(labels[i]) at \(place) of \(width)", line: line)
            if i > 0 { XCTAssertGreaterThanOrEqual(place.minX, places[i - 1].maxX - 0.5, "\(labels[i]) lies on \(labels[i - 1]) at \(width)", line: line) }
        }
    }

    func testItIsOffUntilItIsTurnedOn() {
        XCTAssertFalse(AppSettings().withoutKeys)
        XCTAssertTrue(model.isBare)
        choose(false)
        model.willDisappear()
        model.willAppear()
        XCTAssertFalse(model.isBare, "it counts the next time the keyboard opens")
    }

    /// From a small iPhone with a larger display to the largest one.
    func testEverythingHasRoomOnEveryiPhone() async throws {
        let star = Strings.Strip.rewrite, keys = Strings.Key.allKeys, globe = Strings.Key.nextKeyboard
        let mine = [Strings.Strip.more, Strings.Key.returnKey, Strings.Key.delete, Strings.Voice.dictate]
        let level = Strings.Level.spoken(level: model.style.title)
        for width in [320, 375, 393, 402, 440] as [CGFloat] {
            model.setShowsGlobe(false)
            try await showBar(width)
            try check([keys] + (width < 390 ? [] : [level]) + [star] + mine, width)
            // With a home button, iOS has no globe below the keyboard
            model.setShowsGlobe(true)
            try await showBar(width)
            try check([keys, globe] + (width < 340 ? [] : [star]) + mine, width)
            // After a dictation the row is there, and Delete stays where it was
            let place = button(Strings.Key.delete)?.accessibilityFrame
            model.offerRestyle(inserted: "Hello.", raw: "hello", as: .balanced)
            try await Task.sleep(for: .seconds(0.7))
            if width >= 340 { try check([Strings.Strip.closeStyles, WritingStyle.polish.title, Strings.Key.delete, Strings.Voice.dictate], width) }
            XCTAssertEqual(button(Strings.Key.delete)?.accessibilityFrame.minX ?? 0, place?.minX ?? -1, accuracy: 1)
            XCTAssertEqual(button(Strings.Key.returnKey) != nil, width >= 440, "only where there is room")
            model.closeStyles()
        }
    }

    /// While it listens by itself and nobody talks, everything stays where it is.
    func testTheButtonsStayWhileItWaitsForAVoice() async throws {
        let none = KeyboardModel.SceneContent(suggestions: [], error: "", emojiSearch: "", emojiSearchEmpty: "", voiceSeconds: 1,
                                              clipboardFavourites: [], clipboardRecent: [], clipboardEdit: "")
        let mine = [Strings.Strip.rewrite, Strings.Strip.more, Strings.Key.returnKey, Strings.Key.delete]
        for width in [375, 393, 440] as [CGFloat] {
            model.stage("bare-listening-waits", none)
            try await showBar(width)
            try check([Strings.Key.allKeys] + (width < 390 ? [] : [Strings.Level.spoken(level: model.style.title)]) + mine + [Strings.Voice.finish], width)
            model.stage("bare-listening-writes", none)
            try await Task.sleep(for: .seconds(0.7))
            try check([Strings.Voice.cancel, Strings.Voice.finish], width)
            XCTAssertNil(button(Strings.Key.returnKey))
        }
    }

    /// Its first button brings them, and puts them away from the same place.
    func testAllTheKeysAreOneTapAway() async throws {
        var told = 0
        model.onKeysOpen = { told += 1 }
        for width in [320, 375, 393, 440] as [CGFloat] {
            try await showBar(width)
            let place = try XCTUnwrap(button(Strings.Key.allKeys)).accessibilityFrame
            XCTAssertEqual(button(Strings.Key.allKeys)?.accessibilityActivate(), true)
            XCTAssertFalse(model.isBare)
            try await Task.sleep(for: .seconds(0.7))
            try check([Strings.Key.allKeys, Strings.Level.spoken(level: model.style.title), Strings.Strip.rewrite, Strings.Strip.more, Strings.Voice.dictate], width)
            XCTAssertNil(button(Strings.Key.delete), "that one is a key now")
            XCTAssertEqual(button(Strings.Key.allKeys)?.accessibilityFrame.minX ?? 0, place.minX, accuracy: 1)
            XCTAssertEqual(button(Strings.Key.allKeys)?.accessibilityActivate(), true)
            XCTAssertTrue(model.isBare)
        }
        XCTAssertEqual(told, 8)
        // The next time it is only the bar again
        model.tapKeys()
        model.willDisappear()
        model.willAppear()
        XCTAssertTrue(model.isBare)
        // With the switch off there is no such button
        choose(false)
        model.willDisappear()
        model.willAppear()
        model.tapKeys()
        XCTAssertFalse(model.hasKeysOpen)
        try await showBar(393)
        XCTAssertNil(button(Strings.Key.allKeys))
    }

    /// The keyboard itself, by its button. That iOS follows is only to be seen in a real keyboard.
    func testTheKeyboardGrowsForItsKeys() async throws {
        let controller = KeyboardViewController()
        try await show(controller, width: 393, height: KeyboardTheme.bareHeight)
        XCTAssertEqual(controller.stagedHeight, KeyboardTheme.bareHeight)
        for _ in 0..<2 {
            XCTAssertEqual(button(Strings.Key.allKeys)?.accessibilityActivate(), true)
            XCTAssertEqual(controller.stagedHeight, KeyboardTheme.totalHeight)
            window.frame.size.height = controller.stagedHeight
            try await Task.sleep(for: .seconds(0.8))
            XCTAssertEqual(button(Strings.Key.allKeys)?.accessibilityActivate(), true)
            try await Task.sleep(for: .seconds(0.8))
            XCTAssertEqual(controller.stagedHeight, KeyboardTheme.bareHeight)
            window.frame.size.height = controller.stagedHeight
        }
    }

    /// iOS draws the panel behind the keyboard, as tall as the keyboard asks to be. It never slides, and takes three pictures for every
    /// new height: many small steps lag. So it changes once, together with the bar, and nothing empty is ever above that.
    func testThePanelChangesOnceTogetherWithTheBar() async throws {
        let controller = KeyboardViewController()
        controller.isStill = { false }
        try await show(controller, width: 393, height: KeyboardTheme.bareHeight)
        func tapKeys(_ what: String, until height: CGFloat) async throws {
            var gap: CGFloat = 0, heights: Set<CGFloat> = []
            XCTAssertEqual(button(Strings.Key.allKeys)?.accessibilityActivate(), true)
            XCTAssertEqual(controller.keysAlpha, height == KeyboardTheme.totalHeight ? 1 : 0, "\(what), but not at once")
            for _ in 0..<60 {
                window.frame.size.height = controller.stagedHeight // as iOS does it
                heights.insert(controller.stagedHeight)
                try await Task.sleep(for: .milliseconds(10))
                gap = max(gap, controller.aboveBar)
            }
            XCTAssertLessThan(gap, 2, what)
            XCTAssertEqual(heights, [height], what)
        }
        try await tapKeys("the keys come", until: KeyboardTheme.totalHeight)
        try await tapKeys("the keys go", until: KeyboardTheme.bareHeight)
        controller.stage("bare-emoji-panel-opened", .init(suggestions: [], error: "", emojiSearch: "", emojiSearchEmpty: "", voiceSeconds: 1,
                                                          clipboardFavourites: [], clipboardRecent: [], clipboardEdit: ""))
        window.frame.size.height = controller.stagedHeight
        try await Task.sleep(for: .seconds(0.8))
        try await tapKeys("the emoji go", until: KeyboardTheme.bareHeight)
        XCTAssertNil(button(Strings.Key.letters), "the emoji stay")
        try await tapKeys("the letters come", until: KeyboardTheme.totalHeight)
        let q = try XCTUnwrap(button("q") ?? button("Q"), "no letters").accessibilityFrame
        XCTAssertTrue(controller.view.hitTest(CGPoint(x: q.midX, y: q.midY), with: nil) is KeyboardGridView, "the letters can't be seen")
    }

    /// The three dots: the room above the bar goes while they close, not after, and stays when they are opened again meanwhile.
    func testTheRoomForTheMenuGoesWithIt() async throws {
        let controller = KeyboardViewController()
        controller.isStill = { false }
        try await show(controller, width: 393, height: KeyboardTheme.bareHeight)
        func follow(_ seconds: Double) async throws -> Set<CGFloat> {
            var heights: Set<CGFloat> = []
            for _ in 0..<Int(seconds * 100) {
                window.frame.size.height = controller.stagedHeight // as iOS does it
                heights.insert(controller.stagedHeight)
                try await Task.sleep(for: .milliseconds(10))
            }
            return heights
        }
        controller.stage("bare-fix-offered", .init(suggestions: [], error: "", emojiSearch: "", emojiSearchEmpty: "", voiceSeconds: 1,
                                                   clipboardFavourites: [], clipboardRecent: [], clipboardEdit: ""))
        _ = try await follow(0.8)
        XCTAssertEqual(controller.stagedHeight, BarMenu.bareHeight)
        controller.closeMenu()
        _ = try await follow(0.05)
        controller.openMenu()
        var heights = try await follow(0.8)
        XCTAssertEqual(heights, [BarMenu.bareHeight], "it goes although they are open again")
        controller.closeMenu()
        heights = try await follow(0.25)
        XCTAssertEqual(heights, [BarMenu.bareHeight, KeyboardTheme.bareHeight], "it jumps once")
        XCTAssertEqual(controller.stagedHeight, KeyboardTheme.bareHeight, "it waits until the menu has gone")
    }

    /// It was still in the bar over the emoji, but did nothing.
    func testTheSameButtonPutsTheEmojiAway() async throws {
        let controller = KeyboardViewController()
        try await show(controller, width: 393, height: KeyboardTheme.totalHeight)
        controller.stage("bare-emoji-panel-opened", .init(suggestions: [], error: "", emojiSearch: "", emojiSearchEmpty: "", voiceSeconds: 1,
                                                          clipboardFavourites: [], clipboardRecent: [], clipboardEdit: ""))
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertNotNil(button(Strings.Key.letters), "no emoji")
        XCTAssertEqual(button(Strings.Key.allKeys)?.accessibilityActivate(), true)
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertEqual(controller.stagedHeight, KeyboardTheme.bareHeight)
        XCTAssertNil(button(Strings.Key.letters), "the emoji stay")
        // The letters come back, not the emoji
        XCTAssertEqual(button(Strings.Key.allKeys)?.accessibilityActivate(), true)
        window.frame.size.height = controller.stagedHeight
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertNil(button(Strings.Key.letters))
        let q = try XCTUnwrap(button("q") ?? button("Q"), "no letters").accessibilityFrame // Shift may be on, as at the start of a sentence
        XCTAssertTrue(controller.view.hitTest(CGPoint(x: q.midX, y: q.midY), with: nil) is KeyboardGridView, "the letters can't be seen")
    }

    func testReturnAndDelete() async throws {
        box.before = "Hello"
        model.textDidChange()
        try await showBar(393)
        XCTAssertEqual(button(Strings.Key.delete)?.accessibilityActivate(), true)
        XCTAssertEqual(box.before, "Hell")
        XCTAssertEqual(button(Strings.Key.returnKey)?.accessibilityActivate(), true)
        XCTAssertEqual(box.before, "Hell\n")
        XCTAssertFalse(model.showsSuggestions, "nobody types here")
    }

    /// One row, and as much more as something needs for as long as it is there. The bar stays where it is for the three dots.
    func testItGrowsOnlyForWhatNeedsRoom() async throws {
        let controller = KeyboardViewController()
        try await show(controller, width: 393, height: KeyboardTheme.bareHeight)
        func stage(_ scene: String) async throws -> CGFloat {
            controller.stage(scene, .init(suggestions: [], error: "", emojiSearch: "", emojiSearchEmpty: "", voiceSeconds: 1,
                                          clipboardFavourites: ["One"], clipboardRecent: ["Two"], clipboardEdit: ""))
            window.frame.size.height = controller.stagedHeight
            try await Task.sleep(for: .seconds(0.9))
            return controller.stagedHeight
        }
        let idle = try await stage("bare-keys-light")
        XCTAssertEqual(idle, KeyboardTheme.bareHeight)
        XCTAssertLessThan(idle, KeyboardTheme.rowHeight + 4)
        XCTAssertNil(button("q").flatMap { $0.accessibilityFrame.minY < idle ? $0 : nil }, "no keys")
        let menu = try await stage("bare-fix-offered")
        XCTAssertEqual(menu, BarMenu.bareHeight)
        XCTAssertGreaterThanOrEqual(BarMenu.bareOpen(in: CGSize(width: 393, height: menu)).minY, KeyboardTheme.stripTop - 0.5)
        let clipboard = try await stage("bare-clipboard")
        XCTAssertEqual(clipboard, KeyboardTheme.totalHeight)
        let opened = try await stage("bare-keys-light-opened")
        XCTAssertEqual(opened, KeyboardTheme.totalHeight)
        let q = try XCTUnwrap(button("q")).accessibilityFrame
        XCTAssertTrue(q.minY > KeyboardTheme.bareHeight - 10 && q.maxY < opened, "\(q)")
        // Turned off again while the same keyboard is still there
        _ = try await stage("bare-keys-light")
        let keys = try await stage("keys-light")
        XCTAssertEqual(keys, KeyboardTheme.totalHeight)
    }
}
