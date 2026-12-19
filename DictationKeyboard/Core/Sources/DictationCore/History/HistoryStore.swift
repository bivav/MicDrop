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

    public func begin(mimeType: String, rawMode: Bool) throws -> DictationRecord {
        try locked {
            let record = DictationRecord(rawMode: rawMode, mimeType: mimeType)
            guard FileManager.default.createFile(atPath: audioURL(for: record.id).path, contents: Data()) else {
                throw CocoaError(.fileWriteUnknown)
            }
            var records = loadRecords()
            records.append(record)
            try save(records)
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

    public func audioURL(for id: UUID) -> URL {
        audioDirectory.appendingPathComponent("\(id.uuidString).bin")
    }

    /// Replaces a stored record. A no-op when the record no longer exists (`begin` is the only way to add one), so a
    /// pipeline still running for a deleted (cancelled) dictation can never bring it back.
    public func update(_ record: DictationRecord) throws {
        try locked {
            var records = loadRecords()
            guard let i = records.firstIndex(where: { $0.id == record.id }) else { return }
            records[i] = record
            try save(records)
        }
    }

    /// Removes a record and its audio file. A no-op for an unknown id.
    public func delete(id: UUID) throws {
        try locked {
            var records = loadRecords()
            if let i = records.firstIndex(where: { $0.id == id }) {
                records.remove(at: i)
                try save(records)
            }
            let url = audioURL(for: id)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }

    public func all() -> [DictationRecord] {
        locked { loadRecords().sorted { $0.createdAt > $1.createdAt } }
    }

    /// `.pending` records plus `.recording` ones older than 10 s (the recorder died), the latter reported as `.pending`.
    public func recoverable(now: Date) -> [DictationRecord] {
        all().compactMap { record in
            switch record.status {
            case .pending: return record
            case .recording where now.timeIntervalSince(record.createdAt) > Self.staleRecordingAge:
                var r = record; r.status = .pending; return r
            default: return nil
            }
        }
    }

    /// Keeps at most 200 records, none older than 30 days; deletes the audio of removed records.
    public func prune(now: Date) throws {
        try locked {
            let sorted = loadRecords().sorted { $0.createdAt > $1.createdAt }
            let cutoff = now.addingTimeInterval(-Self.maxAge)
            var kept: [DictationRecord] = []
            for record in sorted {
                if kept.count < Self.maxEntries && record.createdAt >= cutoff {
                    kept.append(record)
                } else {
                    try? FileManager.default.removeItem(at: audioURL(for: record.id))
                }
            }
            if kept.count != sorted.count { try save(kept) }
        }
    }

    public func deleteAudio(for id: UUID) throws {
        try locked {
            let url = audioURL(for: id)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }

    // MARK: - Private

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        Self.lock.lock(); defer { Self.lock.unlock() }
        return try body()
    }

    private func loadRecords() -> [DictationRecord] {
        guard let data = try? Data(contentsOf: recordsURL) else { return [] }
        return (try? Self.decoder.decode([DictationRecord].self, from: data)) ?? []
    }

    private func save(_ records: [DictationRecord]) throws {
        try Self.encoder.encode(records).write(to: recordsURL, options: .atomic)
    }

    private static let encoder: JSONEncoder = JSONEncoder()
    private static let decoder: JSONDecoder = JSONDecoder()
}
