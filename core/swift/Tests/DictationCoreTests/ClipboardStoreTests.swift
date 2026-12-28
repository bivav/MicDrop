import Foundation
import Testing
@testable import DictationCore

struct ClipboardStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard-\(UUID().uuidString)")
    private var store: ClipboardStore { ClipboardStore(directory: folder) }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func anotherStoreSeesIt() throws {
        try store.take("one", marker: "1", now: now)
        let id = try #require(store.list(now: now).recent.first?.id)
        try store.change(now: now) { $0.setFavourite(id, true, now: now) }
        #expect(store.list(now: now).favourites.map(\.text) == ["one"] && store.list(now: now).recent.isEmpty)
    }

    /// What was deleted is still on the clipboard when the keyboard opens again.
    @Test func eachCopyIsTakenOnce() throws {
        #expect(store.isNew("7"))
        try store.take("secret", marker: "7", now: now)
        #expect(!store.isNew("7"))
        let id = try #require(store.list(now: now).recent.first?.id)
        try store.change(now: now) { $0.delete(id) }
        try store.take("secret", marker: "7", now: now)
        #expect(store.list(now: now).clips.isEmpty)
        try store.take("secret", marker: "8", now: now)
        #expect(store.list(now: now).recent.map(\.text) == ["secret"])
    }

    /// A picture, or something secret: nothing is kept, and it isn't looked at again.
    @Test func whatIsSkippedIsSeenToo() throws {
        try store.take(nil, marker: "3", now: now)
        #expect(!store.isNew("3") && store.list(now: now).clips.isEmpty)
    }

    @Test func oldOnesAreGoneFromTheDiskToo() throws {
        try store.take("old one", marker: "1", now: now)
        let later = now + 31 * 86_400
        #expect(store.list(now: later).clips.isEmpty)
        try store.take("new one", marker: "2", now: later)
        #expect(!(try String(contentsOf: folder.appendingPathComponent("clips.json"), encoding: .utf8)).contains("old one"))
    }

    @Test func aDamagedFileIsNotTheEnd() throws {
        try store.take("one", marker: "1", now: now)
        try Data("nonsense".utf8).write(to: folder.appendingPathComponent("clips.json"))
        #expect(store.list(now: now).clips.isEmpty)
        try store.take("two", marker: "2", now: now)
        #expect(store.list(now: now).recent.map(\.text) == ["two"])
    }

    private func setAside() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("clips.damaged-") }
    }

    private func damage(_ text: String = "nonsense") throws {
        try Data(text.utf8).write(to: folder.appendingPathComponent("clips.json"))
    }

    /// The favourites may still be in it.
    @Test func aDamagedFileIsSetAsideNotWrittenOver() throws {
        try store.take("one", marker: "1", now: now)
        try damage("{\"list\": my address")
        try store.take("two", marker: "2", now: now)
        #expect(try setAside().map { try String(contentsOf: $0, encoding: .utf8) } == ["{\"list\": my address"])
        #expect(store.list(now: now).recent.map(\.text) == ["two"])
    }

    /// Nothing that was copied stays longer than it says.
    @Test func whatWasSetAsideCanBeClearedOnItsOwn() throws {
        #expect(!store.canClear())
        try store.change { $0.add("one", now: Date()) }
        #expect(store.canClear())
        try Data("{\"list\": my address".utf8).write(to: folder.appendingPathComponent("clips.json"))
        #expect(store.canClear() && store.list().clips.isEmpty)
        try store.clear()
        #expect(try !store.canClear() && setAside().isEmpty)
    }

    @Test func whatWasSetAsideGoesWithTheClearingOrAfterThirtyDays() throws {
        try store.take("one", marker: "1", now: now)
        try damage()
        try store.take("two", marker: "2", now: now)
        try store.clear(now: now)
        #expect(try setAside().isEmpty && store.list(now: now).clips.isEmpty)

        try damage()
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: folder.appendingPathComponent("clips.json").path)
        try store.take("three", marker: "3", now: now + 29 * 86_400)
        #expect(try setAside().count == 1)
        try store.take("four", marker: "4", now: now + 31 * 86_400)
        #expect(try setAside().isEmpty)
    }

    @Test func itStaysOutOfBackups() throws {
        try store.take("one", marker: "1", now: now)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func itIsOffUntilItIsTurnedOn() throws {
        let name = "clipboard-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var settings = AppSettings.load(from: defaults)
        #expect(!settings.keepsClipboard)
        settings.keepsClipboard = true
        settings.save(to: defaults)
        #expect(AppSettings.load(from: defaults).keepsClipboard)
    }
}
