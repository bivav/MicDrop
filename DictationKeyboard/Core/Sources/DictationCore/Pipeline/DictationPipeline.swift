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

    /// Transcribe -> (cleanup) for a stored record. Safe to call again on `.transcribeFailed`, `.rawOnly` or `.pending` records.
    public func process(_ id: UUID) async -> PipelineOutcome {
        guard var record = history.all().first(where: { $0.id == id }) else { return .nothing }
        let audio = history.audioURL(for: id)

        record.status = .pending
        record.lastError = nil
        try? history.update(record)

        let raw: String
        do {
            raw = try await client.transcribe(audioFile: audio, mimeType: record.mimeType)
        } catch {
            record.status = .transcribeFailed
            record.lastError = error.chipText
            try? history.update(record)
            return .failed(error)
        }

        guard !raw.isEmpty else {
            record.status = .empty
            record.raw = nil
            try? history.update(record)
            try? history.deleteAudio(for: id)
            return .nothing
        }
        record.raw = raw

        if record.rawMode {
            record.cleaned = raw
            record.status = .done
            try? history.update(record)
            try? history.deleteAudio(for: id)
            return .insert(raw)
        }

        let cleanupError: DictationError
        do throws(DictationError) {
            let cleaned = try await client.cleanup(transcript: raw, systemPrompt: settings.effectivePrompt)
            if !cleaned.isEmpty {
                record.cleaned = cleaned
                record.status = .done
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
        try? history.update(record)
        return .insert(raw)
    }

    /// Re-styles a stored raw transcript without re-transcribing. `nil` level means raw: returned as-is, no network.
    /// A level re-runs cleanup with that level's prompt (a custom prompt is deliberately ignored). An empty cleanup
    /// result throws `.emptyResponse`, the same way `process` treats it (there it falls back to raw; here the
    /// caller keeps the text already inserted).
    public func restyle(rawTranscript: String, level: CleanupLevel?) async throws(DictationError) -> String {
        guard let level else { return rawTranscript }
        let cleaned = try await client.cleanup(transcript: rawTranscript, systemPrompt: CleanupPrompt.prompt(for: level))
        guard !cleaned.isEmpty else { throw .emptyResponse }
        return cleaned
    }
}
