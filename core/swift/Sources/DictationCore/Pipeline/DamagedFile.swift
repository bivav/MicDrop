import Foundation

/// A JSON file that can't be understood is kept beside the new one, never written over: what was in it may still be saved by hand.
/// `clips.json` becomes `clips.damaged-<UUID>.json`. It holds the same private things, so it goes when they are cleared.
enum DamagedFile {
    static func setAside(_ file: URL) throws {
        let name = "\(prefix(file))\(UUID().uuidString).json"
        try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent(name))
    }

    /// Those of `file`, or only the ones last written before `date`.
    static func delete(of file: URL, before date: Date = .distantFuture) throws {
        let files = FileManager.default
        for other in try files.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        where other.lastPathComponent.hasPrefix(prefix(file)) {
            let written = try files.attributesOfItem(atPath: other.path)[.modificationDate] as? Date
            if written ?? .distantPast < date { try files.removeItem(at: other) }
        }
    }

    static func isThere(of file: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)) ?? []
        return names.contains { $0.hasPrefix(prefix(file)) }
    }

    private static func prefix(_ file: URL) -> String { file.deletingPathExtension().lastPathComponent + ".damaged-" }
}
