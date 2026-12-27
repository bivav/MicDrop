import Foundation

/// Where a shared sound file waits until the keyboard or the app moves it to History. What takes the file is a program of its own, and
/// `HistoryStore` can't have a third one writing at the same time: a dictation could get lost.
public struct VoiceNoteInbox: Sendable {
    private struct About: Codable { let createdAt: Date, seconds: TimeInterval, mimeType: String }

    private let directory: URL

    public init(directory: URL) { self.directory = directory }

    /// `<AppGroup>/VoiceNotes`, or nil without the App Group.
    public static func shared() -> VoiceNoteInbox? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID)
            .map { VoiceNoteInbox(directory: $0.appendingPathComponent("VoiceNotes", isDirectory: true)) }
    }

    /// Copies the sound file. It is there as a whole or not at all.
    public func put(_ sound: URL, mimeType: String, seconds: TimeInterval, now: Date = Date()) throws {
        let files = FileManager.default, id = UUID().uuidString, unfinished = directory.appendingPathComponent(".\(id)", isDirectory: true)
        try files.createDirectory(at: unfinished, withIntermediateDirectories: true)
        do {
            try files.copyItem(at: sound, to: unfinished.appendingPathComponent("sound"))
            try JSONEncoder().encode(About(createdAt: now, seconds: seconds, mimeType: mimeType)).write(to: unfinished.appendingPathComponent("about.json"))
            try files.moveItem(at: unfinished, to: directory.appendingPathComponent(id, isDirectory: true))
        } catch {
            try? files.removeItem(at: unfinished)
            throw error
        }
    }

    /// Moves everything to History. What History can't take now stays for the next time.
    public func empty(into history: HistoryStore) {
        let files = FileManager.default
        for note in (try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] {
            guard let id = UUID(uuidString: note.lastPathComponent), let data = try? Data(contentsOf: note.appendingPathComponent("about.json")),
                  let about = try? JSONDecoder().decode(About.self, from: data),
                  (try? history.addVoiceNote(note.appendingPathComponent("sound"), id: id, mimeType: about.mimeType, seconds: about.seconds,
                                             now: about.createdAt)) != nil else { continue }
            try? files.removeItem(at: note)
        }
    }
}
