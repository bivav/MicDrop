import Foundation
import Testing
@testable import DictationCore

/// A pretend clipboard. `reads` counts how often its text was asked for, which is when iOS can ask the user.
final class PretendClipboard: PhoneClipboard, @unchecked Sendable {
    var changeCount = 0
    var hasStrings = false
    /// Paste from Other Apps in the iPhone's settings.
    enum Setting { case ask, deny, allow }
    var setting = Setting.allow
    /// What the user presses when iOS asks.
    var saysYes = true
    /// So many reads bring nothing, for no reason that iOS tells.
    var failures = 0
    private(set) var reads = 0
    private var copied: String?

    func copy(_ text: String?) {
        copied = text
        hasStrings = text != nil
        changeCount += 1
    }

    func text() -> CopyRead {
        reads += 1
        if failures > 0 {
            failures -= 1
            return CopyRead(text: nil, wasAsked: false, isRefused: true)
        }
        return CopyRead(text: setting == .allow || setting == .ask && saysYes ? copied : nil, wasAsked: setting == .ask, isRefused: setting == .deny)
    }
}

final class CopyReaderTests {
    private let suite = "copies-\(UUID().uuidString)"
    private var access: PasteAccess { PasteAccess(defaults: UserDefaults(suiteName: suite)!) }
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("copies-\(UUID().uuidString)")
    private var store: ClipboardStore { ClipboardStore(directory: folder) }
    private let clipboard = PretendClipboard()
    private let reader = CopyReader(boot: "today")
    private var kept: [String] { store.list().recent.map(\.text) }

    deinit {
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func eachCopyIsReadOnce() {
        clipboard.copy(" one\n")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .nothingNew)
        #expect(kept == [" one\n"] && clipboard.reads == 1)
        clipboard.copy("two")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(kept == ["two", " one\n"] && clipboard.reads == 2)
    }

    /// The keyboard's process ends often.
    @Test func alsoAfterTheKeyboardStartedAgain() {
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        #expect(CopyReader(boot: "today").look(at: clipboard, keepingIn: store, access: access) == .nothingNew)
        #expect(clipboard.reads == 1)
    }

    /// The count starts again with the phone, so the same count can be another copy.
    @Test func theSameCountAfterARestartIsAnotherCopy() {
        clipboard.copy("yesterday's")
        _ = CopyReader(boot: "yesterday").look(at: clipboard, keepingIn: store, access: access)
        clipboard.copy("today's")
        clipboard.changeCount = 1
        #expect(CopyReader(boot: "today").look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(kept == ["today's", "yesterday's"])
    }

    /// Asking what a picture says would make iOS ask the user for nothing.
    @Test func whatIsNotTextIsNotRead() {
        clipboard.copy(nil)
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(clipboard.reads == 0 && kept.isEmpty)
        #expect(!access.isAsked)
    }

    /// One question from iOS is enough, whatever the answer was: no other copy is read, by any keyboard or by the app.
    @Test(arguments: [true, false]) func afterOneQuestionNothingElseIsRead(saysYes: Bool) {
        (clipboard.setting, clipboard.saysYes) = (.ask, saysYes)
        clipboard.copy("one")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .asked)
        #expect(access.isAsked && kept == (saysYes ? ["one"] : []))
        for text in ["two", "three"] {
            clipboard.copy(text)
            #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .nothingNew)
            #expect(CopyReader(boot: "today").look(at: clipboard, keepingIn: store, access: access) == .nothingNew)
        }
        #expect(clipboard.reads == 1)
    }

    /// Back from the iPhone's settings one look shows whether it is allowed now. What was copied last is kept then.
    @Test func onceItIsAllowedEveryCopyIsKeptAgain() {
        (clipboard.setting, clipboard.saysYes) = (.ask, false)
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        access.openedSettings()
        clipboard.setting = .allow
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(!access.isAsked && kept == ["one"])
        clipboard.copy("two")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(kept == ["two", "one"] && clipboard.reads == 3)
    }

    @Test(arguments: [PretendClipboard.Setting.ask, .deny]) func whoChangedNothingInTheSettingsIsAskedOnce(setting: PretendClipboard.Setting) {
        clipboard.setting = setting
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        access.openedSettings()
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .asked)
        #expect(access.isAsked)
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .nothingNew)
        clipboard.copy("two")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .nothingNew)
        #expect(clipboard.reads == 2)
    }

    /// Allowed in the iPhone's settings without MicDrop's button: whoever opens Clipboard to see why nothing is kept finds it kept again.
    @Test func openingClipboardAfterAnotherCopyLooksAgain() {
        (clipboard.setting, clipboard.saysYes) = (.ask, false)
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        clipboard.setting = .allow
        clipboard.copy("two")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .nothingNew) // only the keyboard was opened
        #expect(CopyReader(boot: "today").look(at: clipboard, keepingIn: store, access: access, isOpening: true) == .looked)
        #expect(!access.isAsked && !access.keepsNothing && kept == ["two"])
        clipboard.copy("three")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(kept == ["three", "two"])
    }

    /// While iOS still asks, that is one question for each copy at most, however often Clipboard is opened.
    @Test func openingClipboardAsksOnceForACopy() {
        (clipboard.setting, clipboard.saysYes) = (.ask, false)
        clipboard.copy("one")
        for _ in 1...3 { _ = reader.look(at: clipboard, keepingIn: store, access: access, isOpening: true) }
        #expect(clipboard.reads == 1)
        clipboard.copy("two")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access, isOpening: true) == .asked)
        for _ in 1...3 { _ = CopyReader(boot: "today").look(at: clipboard, keepingIn: store, access: access, isOpening: true) }
        #expect(clipboard.reads == 2 && access.isAsked)
        clipboard.copy(nil) // a picture says nothing about texts
        _ = reader.look(at: clipboard, keepingIn: store, access: access, isOpening: true)
        #expect(clipboard.reads == 2 && access.isAsked)
    }

    /// The app it came from is gone, or the keyboard was closing.
    @Test func aReadThatFailsOnceStopsNothing() {
        clipboard.failures = 1
        clipboard.copy("one")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(!access.isAsked && access.keepsNothing)
        for look in [reader, CopyReader(boot: "today")] { #expect(look.look(at: clipboard, keepingIn: store, access: access) == .nothingNew) }
        #expect(clipboard.reads == 1)
        clipboard.copy("two")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(!access.keepsNothing && kept == ["two"])
        clipboard.failures = 1 // much later
        clipboard.copy("three")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        clipboard.copy("four")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        #expect(!access.isAsked && kept == ["four", "two"])
    }

    /// Two copies in a row: iOS never allows it, or its question wasn't noticed.
    @Test func twoThatFailCountAsAQuestion() {
        clipboard.setting = .deny
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        clipboard.copy("two")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .asked)
        #expect(access.isAsked)
        clipboard.copy("three")
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .nothingNew)
        #expect(clipboard.reads == 2)
    }

    /// Turned on again, the copy that is there counts as a new one.
    @Test func startingOverForgetsWhatWasRefused() {
        clipboard.failures = 1
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        access.startOver()
        #expect(reader.look(at: clipboard, keepingIn: store, access: access) == .looked)
        #expect(!access.keepsNothing && kept == ["one"])
    }

    /// The copy was kept when iOS asked. The look after the settings is only to see whether it still does.
    @Test func lookingAgainBringsNothingBackThatWasDeleted() throws {
        clipboard.setting = .ask
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        try store.change { $0.clear() }
        access.openedSettings()
        clipboard.setting = .allow
        _ = reader.look(at: clipboard, keepingIn: store, access: access)
        #expect(!access.isAsked && kept.isEmpty)
    }

    /// Otherwise iOS would ask again every second.
    @Test func aFullDiskDoesNotAskAgain() throws {
        let file = folder.appendingPathComponent("file")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: file)
        let broken = ClipboardStore(directory: file) // not a folder, so nothing can be saved in it
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: broken, access: access)
        _ = reader.look(at: clipboard, keepingIn: broken, access: access)
        #expect(clipboard.reads == 1)
    }

    @Test func theStartOfThePhoneHasAName() {
        #expect(!CopyReader.thisBoot.isEmpty && CopyReader.thisBoot == CopyReader.thisBoot)
    }
}
