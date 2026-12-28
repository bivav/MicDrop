import Foundation
import Testing
@testable import DictationCore

struct HistoryStoreTests {
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("hist-\(UUID().uuidString)")
    }
    private func madeDir() throws -> URL {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private func store(_ dir: URL? = nil) -> HistoryStore { HistoryStore(directory: dir ?? tempDir()) }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeRecord(_ store: HistoryStore, age: TimeInterval, status: DictationRecord.Status = .done) throws -> DictationRecord {
        var r = try store.begin(mimeType: "audio/mp4", rawMode: false, now: now)
        r = DictationRecord(id: r.id, createdAt: now.addingTimeInterval(-age), duration: 1, raw: nil, cleaned: nil,
                            status: status, rawMode: false, mimeType: "audio/mp4", lastError: nil)
        try store.update(r)
        // The audio was last written when the record was "created", as for a real recording.
        try FileManager.default.setAttributes([.modificationDate: r.createdAt], ofItemAtPath: store.audioURL(for: r.id).path)
        return r
    }

    @Test func beginCreatesRecordingRecordAndAudioFile() throws {
        let s = store()
        let r = try s.begin(mimeType: "audio/webm", rawMode: true)
        #expect(r.status == .recording)
        #expect(r.rawMode)
        #expect(r.mimeType == "audio/webm")
        #expect(FileManager.default.fileExists(atPath: s.audioURL(for: r.id).path))
        #expect(s.all().map(\.id) == [r.id])
    }

    /// The keyboard can be used for months without the app being opened.
    @Test func aNewDictationClearsOldOnes() throws {
        let s = store()
        let old = try makeRecord(s, age: 31 * 86_400), recent = try makeRecord(s, age: 86_400)
        let new = try s.begin(mimeType: "audio/mp4", rawMode: false, now: now)
        #expect(Set(s.all().map(\.id)) == [recent.id, new.id])
        #expect(!FileManager.default.fileExists(atPath: s.audioURL(for: old.id).path))
    }

    @Test func clearLeavesNothingBehind() throws {
        let dir = tempDir(), s = store(dir)
        let r = try makeRecord(s, age: 5)
        try s.appendAudio(Data([1]), to: r.id)
        try Data("old".utf8).write(to: dir.appendingPathComponent("records.corrupt-1.json"))
        try s.clear()
        #expect(s.all().isEmpty)
        let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)!.allObjects as! [URL]
        #expect(files.map(\.lastPathComponent) == ["audio"])
        try s.update(r) // still being processed: stays deleted
        #expect(s.all().isEmpty)
        #expect(try s.begin(mimeType: "audio/mp4", rawMode: false).status == .recording)
    }

    private func note(_ s: HistoryStore, at time: Date, _ status: DictationRecord.Status) throws -> DictationRecord {
        let sound = FileManager.default.temporaryDirectory.appendingPathComponent("note-\(UUID().uuidString).opus")
        try Data([7, 8]).write(to: sound)
        var r = try s.addVoiceNote(sound, mimeType: "audio/ogg", seconds: 42, now: time)
        #expect(FileManager.default.fileExists(atPath: sound.path), "The other app's file stays")
        r.status = status
        try s.update(r)
        return r
    }

    @Test func aVoiceNoteIsCopiedAndWaits() throws {
        let s = store(), r = try note(s, at: now, .pending)
        #expect(try Data(contentsOf: s.audioURL(for: r.id)) == Data([7, 8]))
        #expect(r.isVoiceNote == true && r.duration == 42 && r.mimeType == "audio/ogg")
        #expect(s.recoverable(now: now).map(\.id) == [r.id], "Picked up again when the app was closed meanwhile")
        #expect(throws: (any Error).self) { try s.addVoiceNote(URL(fileURLWithPath: "/nothing"), mimeType: "audio/ogg", seconds: 1) }
        #expect(s.all().count == 1)
    }

    /// With History off.
    @Test func readVoiceNotesGoAndTheOthersStay() throws {
        let s = store(), old = now.addingTimeInterval(-3601)
        let read = try note(s, at: old, .done), silent = try note(s, at: old, .empty)
        let failed = try note(s, at: old, .transcribeFailed), fresh = try note(s, at: now.addingTimeInterval(-3599), .done)
        let dictation = try makeRecord(s, age: 3601)
        try s.deleteReadVoiceNotes(now: now)
        #expect(Set(s.all().map(\.id)) == [failed.id, fresh.id, dictation.id])
        _ = (read, silent)
    }

    /// Above the keys, the oldest first.
    @Test func aVoiceNoteIsThereToBeReadUntilItIsClosed() throws {
        let s = store(), first = try note(s, at: now.addingTimeInterval(-60), .done), second = try note(s, at: now, .pending)
        _ = try note(s, at: now.addingTimeInterval(-601), .done)
        _ = try makeRecord(s, age: 5)
        #expect(s.unreadVoiceNotes(now: now).map(\.id) == [first.id, second.id])
        try s.markRead([second.id])
        var written = second // it was being written down meanwhile
        written.status = .done
        try s.update(written)
        #expect(s.unreadVoiceNotes(now: now).map(\.id) == [first.id])
        #expect(s.all().first { $0.id == second.id }?.status == .done)
    }

    /// The part that takes the file runs apart from the keyboard and the app, so it leaves History alone.
    @Test func aSharedFileGoesToHistoryOnce() throws {
        let dir = try madeDir(), s = store(dir.appendingPathComponent("History")), inbox = VoiceNoteInbox(directory: dir.appendingPathComponent("Inbox"))
        let sound = dir.appendingPathComponent("sound.opus")
        try Data([7, 8]).write(to: sound)
        inbox.empty(into: s) // nothing was ever shared
        try inbox.put(sound, mimeType: "audio/ogg", seconds: 42, now: now)
        #expect(s.all().isEmpty)
        inbox.empty(into: s)
        inbox.empty(into: s)
        let r = try #require(s.all().first)
        #expect(s.all().count == 1)
        #expect(r.isVoiceNote == true && r.duration == 42 && r.mimeType == "audio/ogg" && r.status == .pending && r.createdAt == now)
        #expect(try Data(contentsOf: s.audioURL(for: r.id)) == Data([7, 8]))
        #expect(FileManager.default.fileExists(atPath: sound.path))
    }

    /// The keyboard and the app may both be at it.
    @Test func theSameSharedFileIsNeverThereTwice() throws {
        let s = store(), id = UUID(), sound = try madeDir().appendingPathComponent("sound")
        try Data([7]).write(to: sound)
        let r = try s.addVoiceNote(sound, id: id, mimeType: "audio/ogg", seconds: 1, now: now)
        var done = r
        done.status = .done
        try s.update(done)
        _ = try s.addVoiceNote(sound, id: id, mimeType: "audio/ogg", seconds: 1, now: now)
        #expect(s.all().map(\.status) == [.done])
    }

    @Test func whatCouldNotGoToHistoryWaits() throws {
        let dir = try madeDir(), inbox = VoiceNoteInbox(directory: dir.appendingPathComponent("Inbox")), sound = dir.appendingPathComponent("sound")
        try Data([7]).write(to: sound)
        try inbox.put(sound, mimeType: "audio/ogg", seconds: 1, now: now)
        let blocked = dir.appendingPathComponent("blocked")
        try Data().write(to: blocked) // a file where the folder should be
        inbox.empty(into: store(blocked))
        let s = store(dir.appendingPathComponent("History"))
        inbox.empty(into: s)
        #expect(s.all().count == 1)
    }

    @Test func aListFromBeforeVoiceNotesIsRead() throws {
        let dir = tempDir(), s = store(dir), r = try makeRecord(s, age: 5)
        let text = try String(contentsOf: dir.appendingPathComponent("records.json"), encoding: .utf8)
        #expect(!text.contains("isVoiceNote"))
        #expect(s.all().map(\.id) == [r.id] && s.all()[0].isVoiceNote == nil)
    }

    @Test func appendAudioConcatenates() throws {
        let s = store()
        let r = try s.begin(mimeType: "audio/mp4", rawMode: false)
        try s.appendAudio(Data([1, 2]), to: r.id)
        try s.appendAudio(Data([3]), to: r.id)
        try s.appendAudio(Data([4, 5]), to: r.id)
        #expect(try Data(contentsOf: s.audioURL(for: r.id)) == Data([1, 2, 3, 4, 5]))
    }

    @Test func allIsNewestFirst() throws {
        let s = store()
        let old = try makeRecord(s, age: 100)
        let new = try makeRecord(s, age: 10)
        let mid = try makeRecord(s, age: 50)
        #expect(s.all().map(\.id) == [new.id, mid.id, old.id])
    }

    @Test func recoverableIncludesStaleRecordingAndPending() throws {
        let s = store()
        let stale = try makeRecord(s, age: 11, status: .recording)
        let fresh = try makeRecord(s, age: 2, status: .recording)
        let pending = try makeRecord(s, age: 5, status: .pending)
        let done = try makeRecord(s, age: 500, status: .done)
        let ids = Set(s.recoverable(now: now).map(\.id))
        #expect(ids == [stale.id, pending.id])
        #expect(!ids.contains(fresh.id) && !ids.contains(done.id))
    }

    @Test func staleRecordingUsesAudioModificationDate() throws {
        let s = store()
        // Created long ago, but its audio is still growing: a live recording, not a dead one.
        let live = try makeRecord(s, age: 60, status: .recording)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-2)],
                                              ofItemAtPath: s.audioURL(for: live.id).path)
        // No audio file at all: falls back to createdAt.
        let noAudio = try makeRecord(s, age: 60, status: .recording)
        try s.deleteAudio(for: noAudio.id)
        let noAudioFresh = try makeRecord(s, age: 2, status: .recording)
        try s.deleteAudio(for: noAudioFresh.id)
        #expect(Set(s.recoverable(now: now).map(\.id)) == [noAudio.id])
    }

    @Test func recoverableSkipsUnexpiredLeaseOnly() throws {
        let s = store()
        var leased = try makeRecord(s, age: 5, status: .pending)
        leased.processingUntil = now.addingTimeInterval(10)
        try s.update(leased)
        var expired = try makeRecord(s, age: 5, status: .pending)
        expired.processingUntil = now.addingTimeInterval(-1)
        try s.update(expired)
        #expect(s.recoverable(now: now).map(\.id) == [expired.id])
    }

    @Test func leaseIsExclusiveUntilExpiry() throws {
        let s = store()
        let r = try makeRecord(s, age: 5, status: .pending)
        let first = try s.lease(r.id, until: now.addingTimeInterval(30), now: now)
        #expect(first?.processingUntil == now.addingTimeInterval(30))
        #expect(try s.lease(r.id, until: now.addingTimeInterval(40), now: now.addingTimeInterval(10)) == nil)
        #expect(try s.lease(r.id, until: now.addingTimeInterval(61), now: now.addingTimeInterval(31)) != nil)
        #expect(try s.lease(UUID(), until: now, now: now) == nil)
    }

    @Test func decodesRecordWrittenBeforeLeaseExisted() throws {
        let dir = tempDir()
        let s = store(dir)
        let id = UUID()
        let json = #"[{"id":"\#(id.uuidString)","createdAt":800000000,"duration":2.5,"raw":"hi","cleaned":"Hi.","status":"done","rawMode":false,"mimeType":"audio/mp4"}]"#
        try Data(json.utf8).write(to: dir.appendingPathComponent("records.json"))
        let r = try #require(s.all().first)
        #expect(r.id == id && r.cleaned == "Hi." && r.status == .done && r.processingUntil == nil)
    }

    @Test func corruptRecordsFileIsMovedAsideNotOverwritten() throws {
        let dir = tempDir()
        let s = store(dir)
        let garbage = Data("{not json".utf8)
        let recordsURL = dir.appendingPathComponent("records.json")
        try garbage.write(to: recordsURL)
        let r = try s.begin(mimeType: "audio/mp4", rawMode: false)
        #expect(s.all().map(\.id) == [r.id])
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix("records.corrupt-") && $0.hasSuffix(".json") }
        #expect(aside.count == 1)
        let name = try #require(aside.first)
        #expect(try Data(contentsOf: dir.appendingPathComponent(name)) == garbage)
    }

    @Test func unreadableRecordsFileThrowsAndIsLeftAlone() throws {
        let dir = tempDir()
        let s = store(dir)
        // A directory where the file should be: reading fails with something other than "no such file".
        let recordsURL = dir.appendingPathComponent("records.json")
        try FileManager.default.createDirectory(at: recordsURL, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try s.begin(mimeType: "audio/mp4", rawMode: false) }
        var isDir: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: recordsURL.path, isDirectory: &isDir) && isDir.boolValue)
        #expect(s.all().isEmpty)
    }

    @Test func missingRecordsFileStartsEmpty() throws {
        let s = store()
        #expect(s.all().isEmpty)
        _ = try s.begin(mimeType: "audio/mp4", rawMode: false)
        #expect(s.all().count == 1)
    }

    @Test func prunesTo200() throws {
        let s = store()
        var all: [DictationRecord] = []
        for i in 0..<205 { all.append(try makeRecord(s, age: Double(205 - i) * 60)) }  // all[0] oldest
        try s.prune(now: now)
        let remaining = s.all()
        #expect(remaining.count == 200)
        for gone in all.prefix(5) {
            #expect(!remaining.contains { $0.id == gone.id })
            #expect(!FileManager.default.fileExists(atPath: s.audioURL(for: gone.id).path))
        }
        #expect(FileManager.default.fileExists(atPath: s.audioURL(for: all[5].id).path))
    }

    @Test func prunesOlderThan30Days() throws {
        let s = store()
        let old = try makeRecord(s, age: 31 * 86_400)
        let recent = try makeRecord(s, age: 29 * 86_400)
        try s.prune(now: now)
        #expect(s.all().map(\.id) == [recent.id])
        #expect(!FileManager.default.fileExists(atPath: s.audioURL(for: old.id).path))
    }

    @Test func survivesReinit() throws {
        let dir = tempDir()
        let first = store(dir)
        let r = try first.begin(mimeType: "audio/mp4", rawMode: false)
        let again = store(dir)
        #expect(again.all() == [r])
    }

    @Test func concurrentUpdatesFromTwoInstancesLoseNothing() async throws {
        let dir = tempDir()
        let a = store(dir), b = store(dir)
        let ids = try (0..<40).map { _ in try a.begin(mimeType: "audio/mp4", rawMode: false).id }
        await withTaskGroup(of: Void.self) { group in
            for (i, id) in ids.enumerated() {
                let s = i % 2 == 0 ? a : b
                group.addTask {
                    var r = try! #require(s.all().first { $0.id == id })
                    r.status = .done
                    r.cleaned = "c\(i)"
                    try! s.update(r)
                }
            }
        }
        let result = store(dir).all()
        #expect(result.count == 40)
        #expect(result.allSatisfy { $0.status == .done && $0.cleaned != nil })
    }

    @Test func deleteRemovesRecordAndAudio() throws {
        let s = store()
        let keep = try s.begin(mimeType: "audio/mp4", rawMode: false)
        let gone = try s.begin(mimeType: "audio/mp4", rawMode: false)
        try s.delete(id: gone.id)
        #expect(s.all().map(\.id) == [keep.id])
        #expect(!FileManager.default.fileExists(atPath: s.audioURL(for: gone.id).path))
        #expect(FileManager.default.fileExists(atPath: s.audioURL(for: keep.id).path))
        try s.delete(id: gone.id) // unknown id: no-op
        #expect(s.all().count == 1)
    }

    @Test func updateOfDeletedRecordIsNoOp() throws {
        let s = store()
        var r = try s.begin(mimeType: "audio/mp4", rawMode: false)
        try s.delete(id: r.id)
        r.status = .pending
        try s.update(r)
        #expect(s.all().isEmpty)
    }

    @Test func deleteAudioRemovesFile() throws {
        let s = store()
        let r = try s.begin(mimeType: "audio/mp4", rawMode: false)
        try s.deleteAudio(for: r.id)
        #expect(!FileManager.default.fileExists(atPath: s.audioURL(for: r.id).path))
    }
}

struct SettingsTests {
    @Test func settingsRoundTripAndDefaults() throws {
        let suite = "test-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        let defaults = AppSettings.load(from: d)
        #expect(defaults.style == .balanced)
        #expect(defaults.maxRecordingSeconds == 120)
        AppSettings(style: .polish, customCleanupPrompt: "custom", maxRecordingSeconds: 60).save(to: d)
        let loaded = AppSettings.load(from: d)
        #expect(loaded.style == .polish && loaded.customCleanupPrompt == "custom")
        #expect(loaded.maxRecordingSeconds == 60)
        #expect(defaults.keepsHistory && loaded.keepsHistory)
        AppSettings(keepsHistory: false).save(to: d)
        #expect(!AppSettings.load(from: d).keepsHistory)
        #expect(defaults.writesIn == nil && loaded.writesIn == nil)
        for language in WritingLanguage.allCases {
            AppSettings(writesIn: language).save(to: d)
            #expect(AppSettings.load(from: d).writesIn == language)
            #expect(AppSettings().taking(from: AppSettings(), to: AppSettings(writesIn: language)).writesIn == language)
        }
        AppSettings().save(to: d)
        #expect(AppSettings.load(from: d).writesIn == nil)
    }

    /// It costs about four times as much, so nothing is sent while you speak unless it was turned on. Balanced and Polish never do.
    @Test func rawIsOnlyTypedLiveWhenItWasTurnedOn() throws {
        let suite = "test-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        #expect(!AppSettings.load(from: d).typesLive(raw: true))
        AppSettings(typesRawLive: true).save(to: d)
        let on = AppSettings.load(from: d)
        #expect(on.typesLive(raw: true) && !on.typesLive(raw: false))
        #expect(AppSettings().taking(from: AppSettings(), to: on) == on)
    }

    /// The clipboard was turned on in the keyboard while Settings was open.
    @Test func onlyWhatWasChangedIsSaved() {
        let shown = AppSettings(), stored = AppSettings(style: .raw, keepsClipboard: true)
        var changed = shown
        changed.customCleanupPrompt = "short"
        #expect(stored.taking(from: shown, to: changed) == AppSettings(style: .raw, customCleanupPrompt: "short", keepsClipboard: true))
        #expect(stored.taking(from: shown, to: shown) == stored)
    }

    @Test func setupStatusMergeOverwritesOnlyNonNil() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ss-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        #expect(SetupStatus.read(from: dir) == SetupStatus(micGranted: nil, fullAccess: nil))
        try SetupStatus(micGranted: true, fullAccess: nil).merged(into: dir)
        try SetupStatus(micGranted: nil, fullAccess: false).merged(into: dir)
        #expect(SetupStatus.read(from: dir) == SetupStatus(micGranted: true, fullAccess: false))
        try SetupStatus(micGranted: false, fullAccess: nil).merged(into: dir)
        #expect(SetupStatus.read(from: dir) == SetupStatus(micGranted: false, fullAccess: false))
        try Data("garbage".utf8).write(to: dir.appendingPathComponent("status.json"))
        #expect(SetupStatus.read(from: dir) == SetupStatus(micGranted: nil, fullAccess: nil))
    }
}
