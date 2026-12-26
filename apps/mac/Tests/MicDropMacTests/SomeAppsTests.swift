import AppKit
import Testing
@testable import MicDropMac

/// Since macOS 27.3 MicDrop can be allowed for some apps only. Then it reserves its keys, as macOS shows it no others.
@MainActor
struct SomeAppsTests {
    private func watcher(_ access: Access = .someApps) -> KeyWatcher {
        let watcher = KeyWatcher(access: access)
        watcher.isPasswordBox = { false }
        return watcher
    }
    private let clipboard: CGEventFlags = [.maskControl, .maskCommand]

    @Test func onlyWhatIsNeededIsReserved() throws {
        let watcher = watcher(), v = Int64(try #require(KeyLayout.key(for: "v")))
        #expect(watcher.wanted == [.talk: .end])
        watcher.onClipboard = {}
        #expect(watcher.wanted == [.talk: .end, .clipboard: Shortcut(key: v, modifiers: clipboard.rawValue)])
        watcher.pressed(.talk, down: true, at: 1)
        #expect(watcher.wanted == [.talk: .end, .esc: Shortcut(key: KeyWatcher.escKey)]) // Esc is only ours while listening
        watcher.pressed(.talk, down: false, at: 1.1)
        watcher.pressed(.esc, down: true, at: 2)
        #expect(watcher.wanted[.esc] == nil && !watcher.machine.isListening)
        watcher.onClipboard = nil
        watcher.onPick = { _ in }
        #expect(watcher.wanted.isEmpty) // or the card would never get the key that is picked
    }

    @Test func nothingIsReservedWhenItSeesTheKeys() {
        #expect(watcher(.allApps).wanted.isEmpty && watcher(.none).wanted.isEmpty)
    }

    @Test func aTapAndAHold() async throws {
        let watcher = watcher()
        var actions: [PressMachine.Action] = []
        watcher.onAction = { actions.append($0) }
        for (down, at) in [(true, 1.0), (false, 1.1), (true, 3), (false, 3.1), (true, 5), (false, 6)] { watcher.pressed(.talk, down: down, at: at) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(actions == [.start, .keepListening, .finish, .start, .finish])
    }

    @Test func itNeverStartsInAPasswordBox() {
        let watcher = watcher()
        watcher.isPasswordBox = { true }
        watcher.pressed(.talk, down: true, at: 1); watcher.pressed(.talk, down: false, at: 1.1)
        #expect(!watcher.machine.isListening)
        watcher.isPasswordBox = { false }
        watcher.pressed(.talk, down: true, at: 2); watcher.pressed(.talk, down: false, at: 2.1)
        watcher.isPasswordBox = { true }
        watcher.pressed(.talk, down: true, at: 4)
        #expect(!watcher.machine.isListening) // but it can end there
    }

    @Test func aLoneModifierNeedsAllApps() async throws {
        let some = watcher(), right = Shortcut(key: 61), option = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
        some.shortcut = right
        #expect(some.wanted.isEmpty && !some.canUse(right) && watcher(.allApps).canUse(right) && some.canUse(.end))
        var picks: [Shortcut.Pick] = []
        some.onPick = { picks.append($0) }
        for flags in [option, []] {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 61, keyDown: flags == option)!
            event.flags = flags
            _ = some.handle(.flagsChanged, event)
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(picks == [.no(MacText.Settings.needsAllApps)])
    }

    @Test func wordsForAnAppThatIsNotAllowedAreCopied() {
        #expect(Place.Landing.type.when(allowed: false) == .type) // the app told about its box, so it is allowed
        #expect(Place.Landing.typeAndKeep.when(allowed: false) == .notAllowed)
        #expect(Place.Landing.typeAndKeep.when(allowed: true) == .typeAndKeep)
        #expect(Place.Landing.copy.when(allowed: false) == .copy)
    }

    @Test func chromeIsWokenOnceAndThenLeftAlone() {
        let woken = ScreenReader.Woken(), start = Date()
        #expect(woken.isTime(for: 1, now: start) && !woken.isTime(for: 1, now: start + 0.08) && woken.isTime(for: 2, now: start + 0.08))
        #expect(woken.isTime(for: 1, now: start + ScreenReader.Woken.pause + 1))
    }

    @Test func onlyAnOldMacWaitsForAccessibility() {
        #expect(Access.of(newer: true, all: false, any: false) == .someApps && Access.of(newer: true, all: true, any: true) == .allApps)
        #expect(Access.of(newer: false, all: false, any: false) == Access.none && Access.of(newer: false, all: false, any: true) == .allApps)
    }
}
