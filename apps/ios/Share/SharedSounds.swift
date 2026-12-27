import DictationCore
import Foundation
import UniformTypeIdentifiers

/// The sound files that another app shares, on their way to `VoiceNoteInbox`.
@MainActor enum SharedSounds {
    /// What to tell. Nil when all of them are saved.
    static func save(_ files: [NSItemProvider], to inbox: VoiceNoteInbox?) async -> String? {
        guard !files.isEmpty else { return Strings.VoiceNote.cannotRead }
        guard let inbox else { return Strings.VoiceNote.notSaved }
        var problem: String?
        for file in files {
            do { try await save(file, to: inbox) }
            catch VoiceNote.Problem.unreadable { problem = Strings.VoiceNote.cannotRead }
            catch VoiceNote.Problem.tooBig { problem = Strings.VoiceNote.tooBig }
            catch { problem = Strings.VoiceNote.notSaved }
        }
        return problem
    }

    private static func save(_ file: NSItemProvider, to inbox: VoiceNoteInbox) async throws {
        let sound = try await copy(of: file)
        defer { try? FileManager.default.removeItem(at: sound) }
        let note = try await VoiceNote(sound)
        defer { note.deleteConverted() }
        try inbox.put(note.file, mimeType: note.mimeType, seconds: note.seconds)
    }

    /// iOS deletes its own copy as soon as it has been handed over.
    private static func copy(of file: NSItemProvider) async throws -> URL {
        guard let type = file.registeredContentTypes.first(where: { $0.conforms(to: .audio) }) else { throw VoiceNote.Problem.unreadable }
        return try await withCheckedThrowingContinuation { done in
            _ = file.loadFileRepresentation(for: type) { url, _, _ in
                done.resume(with: Result {
                    guard let url else { throw VoiceNote.Problem.unreadable }
                    let ending = url.pathExtension.isEmpty ? type.preferredFilenameExtension ?? "" : url.pathExtension
                    let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ending)")
                    try FileManager.default.copyItem(at: url, to: copy)
                    return copy
                })
            }
        }
    }
}
