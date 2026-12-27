import AVFoundation
import DictationCore

/// A sound file from another app, ready for OpenAI.
struct VoiceNote {
    enum Problem: Error { case unreadable, tooBig }

    let file: URL
    let mimeType: String
    let seconds: TimeInterval
    /// Made here, so it has to be deleted.
    let isConverted: Bool

    init(_ url: URL) async throws {
        let sound = AVURLAsset(url: url)
        guard let tracks = try? await sound.loadTracks(withMediaType: .audio), !tracks.isEmpty,
              let length = try? await sound.load(.duration), length.isNumeric, let start = Self.start(of: url)
        else { throw Problem.unreadable }
        seconds = length.seconds
        if let type = SoundFile.type(start: start) {
            (file, mimeType, isConverted) = (url, type, false)
        } else {
            let made = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
            guard let export = AVAssetExportSession(asset: sound, presetName: AVAssetExportPresetAppleM4A) else { throw Problem.unreadable }
            do { try await export.export(to: made, as: .m4a) } catch {
                try? FileManager.default.removeItem(at: made)
                throw Problem.unreadable
            }
            (file, mimeType, isConverted) = (made, "audio/mp4", true)
        }
        guard let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, size <= SoundFile.mostBytes else {
            deleteConverted()
            throw Problem.tooBig
        }
    }

    func deleteConverted() { if isConverted { try? FileManager.default.removeItem(at: file) } }

    private static func start(of url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: SoundFile.startLength)
    }
}
