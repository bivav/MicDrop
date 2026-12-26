import Foundation

public enum PipelineOutcome: Equatable, Sendable { case insert(String), nothing, failed(DictationError) }

public struct DictationPipeline: Sendable {
    private let client: OpenAIClient
    private let history: HistoryStore
    private let settings: AppSettings

    public init(client: OpenAIClient, history: HistoryStore, settings: AppSettings) {
        self.client = client
        self.history = history
        self.settings = settings
    }

    /// How long a process owns a record beyond the wait for its answer, for the upload; renewed after transcription.
    static let leaseMargin: TimeInterval = 30

    /// Transcribe -> (cleanup) for a stored record. Safe to call again on `.transcribeFailed`, `.rawOnly` or `.pending`
    /// records; returns `.nothing` without any request for `.done`/`.empty` records and for records another process
    /// (keyboard or app) holds an unexpired lease on. A `.rawOnly` record that has its raw transcript only re-runs
    /// cleanup. `heard`: what was heard while it was said, so the recording isn't sent as well.
    public func process(_ id: UUID, heard: String? = nil) async -> PipelineOutcome {
        let audio = history.audioURL(for: id)
        let audioBytes = (try? audio.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let lease = OpenAIClient.transcriptionTimeout(audioBytes: audioBytes) + Self.leaseMargin
        guard let stored = history.all().first(where: { $0.id == id }),
              stored.status != .done, stored.status != .empty,
              let leased = try? history.lease(id, until: Date().addingTimeInterval(lease), now: Date())
        else { return .nothing }
        var record = leased
        let storedRaw = record.status == .rawOnly && !record.rawMode ? record.raw.flatMap { $0.isEmpty ? nil : $0 } : nil

        record.status = .pending
        record.lastError = nil
        try? history.update(record)

        let raw: String
        if let storedRaw {
            raw = storedRaw
        } else if let heard, !heard.isEmpty {
            raw = heard
        } else {
            do {
                raw = try await client.transcribe(audioFile: audio, mimeType: record.mimeType)
            } catch {
                record.status = .transcribeFailed
                record.lastError = error.chipText
                record.processingUntil = nil
                try? history.update(record)
                return .failed(error)
            }
        }

        guard !raw.isEmpty else {
            record.status = .empty
            record.raw = nil
            record.processingUntil = nil
            try? history.update(record)
            try? history.deleteAudio(for: id)
            return .nothing
        }
        record.raw = raw
        // "… in Nepali" at the end picks the script; the command itself is never typed.
        let command = LanguageCommand.parse(raw)

        if record.rawMode {
            record.cleaned = command.text
            record.status = .done
            record.processingUntil = nil
            try? history.update(record)
            try? history.deleteAudio(for: id)
            return .insert(command.text)
        }

        // Transcription can take most of the lease; renew it for the cleanup call.
        record.processingUntil = Date().addingTimeInterval(OpenAIClient.chatTimeout(length: command.text.count)
                                                                 + Self.leaseMargin)
        try? history.update(record)

        let cleanupError: DictationError
        do throws(DictationError) {
            let cleaned = try await client.cleanup(transcript: command.text,
                                                   systemPrompt: settings.effectivePrompt(script: command.script))
            if !cleaned.isEmpty {
                record.cleaned = cleaned
                record.status = .done
                record.processingUntil = nil
                try? history.update(record)
                try? history.deleteAudio(for: id)
                return .insert(cleaned)
            }
            cleanupError = .emptyResponse
        } catch {
            cleanupError = error
        }
        record.status = .rawOnly
        record.lastError = cleanupError.chipText
        record.processingUntil = nil
        try? history.update(record)
        return .insert(command.text)
    }

    /// Re-styles a stored raw transcript without re-transcribing. `nil` level means raw: returned as-is, no network.
    /// A level re-runs cleanup with that level's prompt (a custom prompt is deliberately ignored). An empty cleanup
    /// result throws `.emptyResponse`, the same way `process` treats it (there it falls back to raw; here the
    /// caller keeps the text already inserted).
    /// A trailing language command in the raw transcript applies here too.
    public func restyle(rawTranscript: String, level: CleanupLevel?) async throws(DictationError) -> String {
        let command = LanguageCommand.parse(rawTranscript)
        guard let level else { return command.text }
        let cleaned = try await client.cleanup(transcript: command.text,
                                               systemPrompt: CleanupPrompt.prompt(for: level,
                                                                                  script: command.script ?? .romanized))
        guard !cleaned.isEmpty else { throw .emptyResponse }
        return cleaned
    }
}
