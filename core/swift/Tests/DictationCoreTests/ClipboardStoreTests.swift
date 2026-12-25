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
