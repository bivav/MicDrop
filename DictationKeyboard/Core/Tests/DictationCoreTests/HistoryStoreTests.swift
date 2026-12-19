import Foundation
import Testing
@testable import DictationCore

struct HistoryStoreTests {
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("hist-\(UUID().uuidString)")
    }
    private func store(_ dir: URL? = nil) -> HistoryStore { HistoryStore(directory: dir ?? tempDir()) }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeRecord(_ store: HistoryStore, age: TimeInterval, status: DictationRecord.Status = .done) throws -> DictationRecord {
        var r = try store.begin(mimeType: "audio/mp4", rawMode: false)
        r = DictationRecord(id: r.id, createdAt: now.addingTimeInterval(-age), duration: 1, raw: nil, cleaned: nil,
                            status: status, rawMode: false, mimeType: "audio/mp4", lastError: nil)
        try store.update(r)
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
        #expect(defaults.cleanupLevel == .balanced)
        #expect(defaults.maxRecordingSeconds == 120)
        AppSettings(cleanupLevel: .light, customCleanupPrompt: "custom", maxRecordingSeconds: 60).save(to: d)
        let loaded = AppSettings.load(from: d)
        #expect(loaded.cleanupLevel == .light && loaded.customCleanupPrompt == "custom")
        #expect(loaded.maxRecordingSeconds == 60)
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
