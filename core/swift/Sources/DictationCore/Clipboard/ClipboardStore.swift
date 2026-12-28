import Foundation

/// Keeps a `ClipList` in `clips.json`. Read from the disk every time, so the app and the keyboard see each other's changes; like
/// `HistoryStore`, only calls within one process wait for each other.
public final class ClipboardStore: @unchecked Sendable {
    private struct Saved: Codable {
        var list = ClipList()
        /// The copy that was looked at last, as the system counts them.
        var seen: String?
    }

    private let directory: URL
    private var file: URL { directory.appendingPathComponent("clips.json") }
    private static let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var place = directory, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? place.setResourceValues(values)
    }

    /// `<AppGroup>/Clipboard`, or nil when the App Group container is unavailable.
    public static func shared() -> ClipboardStore? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID)
            .map { ClipboardStore(directory: $0.appendingPathComponent("Clipboard", isDirectory: true)) }
    }

    public func list(now: Date = Date()) -> ClipList {
        var list = locked { ((try? load()) ?? Saved()).list }
        list.prune(now: now)
        return list
    }

    /// Whether this copy wasn't looked at yet. `marker` is what the system counts copies with.
    public func isNew(_ marker: String) -> Bool { locked { (try? load())?.seen != marker } }

    /// Keeps a copy, once. `text` is nil when it isn't text or is secret: then it only counts as seen.
    public func take(_ text: String?, marker: String, now: Date = Date()) throws {
        try locked {
            var saved = try load()
            guard saved.seen != marker else { return }
            try? DamagedFile.delete(of: file, before: now - ClipList.maxAge)
            saved.seen = marker
            if let text { saved.list.add(text, now: now) }
            saved.list.prune(now: now)
            try save(saved)
        }
    }

    public func change(now: Date = Date(), _ change: (inout ClipList) -> Void) throws {
        try locked {
            var saved = try load()
            change(&saved.list)
            saved.list.prune(now: now)
            try save(saved)
        }
    }

    /// Whether `clear` would take anything away: a damaged file holds copies as well.
    public func canClear(now: Date = Date()) -> Bool { !list(now: now).recent.isEmpty || locked { DamagedFile.isThere(of: file) } }

    /// All but the favourites. A damaged file that was set aside goes too.
    public func clear(now: Date = Date()) throws {
        try change(now: now) { $0.clear() }
        try locked { try DamagedFile.delete(of: file) }
    }

    // MARK: - Private

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        Self.lock.lock(); defer { Self.lock.unlock() }
        return try body()
    }

    /// Empty when there is no file yet. A damaged one is set aside. Another error throws, so a file that couldn't be read isn't written
    /// over.
    private func load() throws -> Saved {
        let data: Data
        do { data = try Data(contentsOf: file) } catch let error as CocoaError where error.code == .fileReadNoSuchFile { return Saved() }
        if let saved = try? JSONDecoder().decode(Saved.self, from: data) { return saved }
        try DamagedFile.setAside(file)
        return Saved()
    }

    private func save(_ saved: Saved) throws { try JSONEncoder().encode(saved).write(to: file, options: .atomic) }
}
