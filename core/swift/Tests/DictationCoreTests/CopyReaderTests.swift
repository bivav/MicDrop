import Foundation
import Testing
@testable import DictationCore

/// A pretend clipboard. `reads` counts how often its text was asked for, which is when iOS asks the user.
final class PretendClipboard: PhoneClipboard, @unchecked Sendable {
    var changeCount = 0
    var hasStrings = false
    var isAllowed = true
    private(set) var reads = 0
    private var copied: String?

    func copy(_ text: String?) {
        copied = text
        hasStrings = text != nil
        changeCount += 1
    }

    func text() -> String? {
        reads += 1
        return isAllowed ? copied : nil
    }
}

struct CopyReaderTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("copies-\(UUID().uuidString)")
    private var store: ClipboardStore { ClipboardStore(directory: folder) }
    private let clipboard = PretendClipboard()
    private let reader = CopyReader(boot: "today")
    private var kept: [String] { store.list().recent.map(\.text) }

    @Test func eachCopyIsReadOnce() {
        clipboard.copy(" one\n")
        #expect(reader.look(at: clipboard, keepingIn: store) == .looked)
        #expect(reader.look(at: clipboard, keepingIn: store) == .nothingNew)
        #expect(kept == [" one\n"] && clipboard.reads == 1)
        clipboard.copy("two")
        #expect(reader.look(at: clipboard, keepingIn: store) == .looked)
        #expect(kept == ["two", " one\n"] && clipboard.reads == 2)
    }

    /// The keyboard's process ends often.
    @Test func alsoAfterTheKeyboardStartedAgain() {
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: store)
        #expect(CopyReader(boot: "today").look(at: clipboard, keepingIn: store) == .nothingNew)
        #expect(clipboard.reads == 1)
    }

    /// The count starts again with the phone, so the same count can be another copy.
    @Test func theSameCountAfterARestartIsAnotherCopy() {
        clipboard.copy("yesterday's")
        _ = CopyReader(boot: "yesterday").look(at: clipboard, keepingIn: store)
        clipboard.copy("today's")
        clipboard.changeCount = 1
        #expect(CopyReader(boot: "today").look(at: clipboard, keepingIn: store) == .looked)
        #expect(kept == ["today's", "yesterday's"])
    }

    /// Asking what a picture says would make iOS ask the user for nothing.
    @Test func whatIsNotTextIsNotRead() {
        clipboard.copy(nil)
        #expect(reader.look(at: clipboard, keepingIn: store) == .looked)
        #expect(clipboard.reads == 0 && kept.isEmpty)
        #expect(!reader.wasRefused)
    }

    @Test func aRefusedCopyIsNotAskedForAgain() {
        clipboard.isAllowed = false
        clipboard.copy("one")
        #expect(reader.look(at: clipboard, keepingIn: store) == .refused)
        #expect(reader.wasRefused)
        #expect(reader.look(at: clipboard, keepingIn: store) == .nothingNew)
        #expect(clipboard.reads == 1 && reader.wasRefused)
        clipboard.isAllowed = true
        clipboard.copy("two")
        _ = reader.look(at: clipboard, keepingIn: store)
        #expect(!reader.wasRefused && kept == ["two"])
    }

    /// Otherwise iOS would ask again every second.
    @Test func aFullDiskDoesNotAskAgain() throws {
        let file = folder.appendingPathComponent("file")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: file)
        let broken = ClipboardStore(directory: file) // not a folder, so nothing can be saved in it
        clipboard.copy("one")
        _ = reader.look(at: clipboard, keepingIn: broken)
        _ = reader.look(at: clipboard, keepingIn: broken)
        #expect(clipboard.reads == 1)
    }

    @Test func theStartOfThePhoneHasAName() {
        #expect(!CopyReader.thisBoot.isEmpty && CopyReader.thisBoot == CopyReader.thisBoot)
    }
}
