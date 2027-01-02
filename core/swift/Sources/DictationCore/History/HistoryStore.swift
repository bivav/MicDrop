import Foundation

/// Persists dictation records (`records.json`, written atomically) and their audio (`audio/<uuid>.bin`).
/// State is re-read from disk on every call so the app and keyboard extension see each other's writes;
/// a single process-wide lock (shared by every instance, whatever its directory) serializes the read-modify-write
/// cycles of all instances within one process. There is NO cross-process lock: if the app and the keyboard extension
/// update `records.json` at the same instant, the later atomic write wins and may drop the other's change.
public final class HistoryStore: @unchecked Sendable {
    public static let maxEntries = 200
    public static let maxAge: TimeInterval = 30 * 86_400
    public static let staleRecordingAge: TimeInterval = 10

    private let directory: URL
    private let audioDirectory: URL
    private let recordsURL: URL
    private static let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
        self.audioDirectory = directory.appendingPathComponent("audio", isDirectory: true)
        self.recordsURL = directory.appendingPathComponent("records.json")
        try? FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
    }

    /// `<AppGroup>/History`, or nil when the App Group container is unavailable (e.g. macOS tests).
    public static func shared() -> HistoryStore? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID)
        else { return nil }
        return HistoryStore(directory: base.appendingPathComponent("History", isDirectory: true))
    }

    /// Also prunes, so History stays small even if the app is never opened.
    public func begin(mimeType: String, rawMode: Bool, now: Date = Date()) throws -> DictationRecord {
        try locked {
            let record = DictationRecord(createdAt: now, rawMode: rawMode, mimeType: mimeType)
            guard FileManager.default.createFile(atPath: audioURL(for: record.id).path, contents: Data()) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try save(pruned(try loadRecords(), to: Self.maxEntries - 1, now: now) + [record])
            return record
        }
    }

    public func appendAudio(_ data: Data, to id: UUID) throws {
        try locked {
            let handle = try FileHandle(forWritingTo: audioURL(for: id))
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        }
    }

    /// The same sound in another format, in place of the one that is there.
    public func replaceAudio(with data: Data, for id: UUID) throws {
        try locked {
            let url = audioURL(for: id)
            guard FileManager.default.fileExists(atPath: url.path) else { return } // deleted meanwhile
            try data.write(to: url, options: .atomic)
        }
    }

    public func audioURL(for id: UUID) -> URL {
        audioDirectory.appendingPathComponent("\(id.uuidString).bin")
    }

    /// Replaces a stored record. A no-op when the record no longer exists (`begin` is the only way to add one), so a
    /// pipeline still running for a deleted (cancelled) dictation can never bring it back.
    public func update(_ record: DictationRecord) throws {
        try locked {
            var records = try loadRecords()
            guard let i = records.firstIndex(where: { $0.id == record.id }) else { return }
            records[i] = record
            try save(records)
        }
    }

    /// Takes the processing lease on a record: sets `processingUntil` to `until` and returns the updated record, in
    /// one locked read-modify-write. Returns nil when the record is gone, already finished (.done/.empty), or another
    /// process's lease hasn't expired.
    public func lease(_ id: UUID, until: Date, now: Date) throws -> DictationRecord? {
        try locked {
            var records = try loadRecords()
            guard let i = records.firstIndex(where: { $0.id == id }), !records[i].isLeased(at: now),
                  records[i].status != .done, records[i].status != .empty else { return nil }
            records[i].processingUntil = until
            try save(records)
            return records[i]
        }
    }

    /// Removes a record and its audio file. A no-op for an unknown id.
    public func delete(id: UUID) throws {
        try locked {
            var records = try loadRecords()
            if let i = records.firstIndex(where: { $0.id == id }) {
                records.remove(at: i)
                try save(records)
            }
            let url = audioURL(for: id)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }

    public func all() -> [DictationRecord] {
        locked { ((try? loadRecords()) ?? []).sorted { $0.createdAt > $1.createdAt } }
    }

    /// `.pending` records plus `.recording` ones whose audio hasn't grown for 10 s (the recorder died), the latter
    /// reported as `.pending`. Records another process holds an unexpired processing lease on are skipped.
    public func recoverable(now: Date) -> [DictationRecord] {
        all().compactMap { record in
            guard !record.isLeased(at: now) else { return nil }
            switch record.status {
            case .pending: return record
            case .recording where now.timeIntervalSince(lastAudioWrite(record)) > Self.staleRecordingAge:
                var r = record; r.status = .pending; return r
            default: return nil
            }
        }
    }

    /// When the record's audio was last appended to; its creation time if the file is missing.
    private func lastAudioWrite(_ record: DictationRecord) -> Date {
        let attributes = try? FileManager.default.attributesOfItem(atPath: audioURL(for: record.id).path)
        return attributes?[.modificationDate] as? Date ?? record.createdAt
    }

    /// Keeps at most 200 records, none older than 30 days; deletes the audio of removed records.
    public func prune(now: Date) throws {
        try locked {
            let records = try loadRecords()
            let kept = pruned(records, to: Self.maxEntries, now: now)
            if kept.count != records.count { try save(kept) }
        }
    }

    /// The newest `limit` that aren't too old; deletes the audio of the others.
    private func pruned(_ records: [DictationRecord], to limit: Int, now: Date) -> [DictationRecord] {
        let cutoff = now.addingTimeInterval(-Self.maxAge)
        var kept: [DictationRecord] = []
        for record in records.sorted(by: { $0.createdAt > $1.createdAt }) {
            if kept.count < limit && record.createdAt >= cutoff {
                kept.append(record)
            } else {
                try? FileManager.default.removeItem(at: audioURL(for: record.id))
            }
        }
        return kept
    }

    /// Deletes every record, all audio, and any damaged list that was set aside.
    public func clear() throws {
        try locked {
            for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                try FileManager.default.removeItem(at: url)
            }
            try FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        }
    }

    public func deleteAudio(for id: UUID) throws {
        try locked {
            let url = audioURL(for: id)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }

    /// Something for every time the list is saved, also by another process: the keyboard does while the app shows it. It ends with the
    /// task that waits for it.
    public func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { changes in
            // The list is a new file each time, so it is the folder that changes. The recordings have their own.
            let folder = open(directory.path, O_EVTONLY)
            guard folder >= 0 else { return changes.finish() }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: .write, queue: .global(qos: .userInitiated))
            source.setEventHandler { changes.yield() }
            source.setCancelHandler { close(folder) }
            changes.onTermination = { _ in source.cancel() }
            source.activate()
        }
    }

    // MARK: - Private

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        Self.lock.lock(); defer { Self.lock.unlock() }
        return try body()
    }

    /// Empty when `records.json` doesn't exist yet. Any other read error throws, so a mutation never overwrites a
    /// file it couldn't read. An undecodable file is moved aside to `records.corrupt-<unix time>.json` (kept for
    /// inspection) and History starts empty.
    private func loadRecords() throws -> [DictationRecord] {
        let data: Data
        do {
            data = try Data(contentsOf: recordsURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        do {
            return try Self.decoder.decode([DictationRecord].self, from: data)
        } catch {
            try moveCorruptFileAside()
            return []
        }
    }

    private func moveCorruptFileAside() throws {
        let stamp = Int(Date().timeIntervalSince1970)
        var target = directory.appendingPathComponent("records.corrupt-\(stamp).json")
        if FileManager.default.fileExists(atPath: target.path) {
            target = directory.appendingPathComponent("records.corrupt-\(stamp)-\(UUID().uuidString).json")
        }
        try FileManager.default.moveItem(at: recordsURL, to: target)
    }

    private func save(_ records: [DictationRecord]) throws {
        try Self.encoder.encode(records).write(to: recordsURL, options: .atomic)
    }

    private static let encoder: JSONEncoder = JSONEncoder()
    private static let decoder: JSONDecoder = JSONDecoder()
}
