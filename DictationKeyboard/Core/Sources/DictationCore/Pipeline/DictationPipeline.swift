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

    /// How long a process owns a record it is processing; renewed after transcription.
    public static let leaseDuration: TimeInterval = 30

    /// Transcribe -> (cleanup) for a stored record. Safe to call again on `.transcribeFailed`, `.rawOnly` or `.pending`
    /// records; returns `.nothing` without any request for `.done`/`.empty` records and for records another process
    /// (keyboard or app) holds an unexpired lease on. A `.rawOnly` record that has its raw transcript only re-runs
    /// cleanup.
    public func process(_ id: UUID) async -> PipelineOutcome {
        guard let stored = history.all().first(where: { $0.id == id }),
              stored.status != .done, stored.status != .empty,
              let leased = try? history.lease(id, until: Date().addingTimeInterval(Self.leaseDuration), now: Date())
        else { return .nothing }
        var record = leased
        let audio = history.audioURL(for: id)
        let storedRaw = record.status == .rawOnly && !record.rawMode ? record.raw.flatMap { $0.isEmpty ? nil : $0 } : nil

        record.status = .pending
        record.lastError = nil
        try? history.update(record)

        let raw: String
        if let storedRaw {
            raw = storedRaw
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

        if record.rawMode {
            record.cleaned = raw
            record.status = .done
            record.processingUntil = nil
            try? history.update(record)
            try? history.deleteAudio(for: id)
            return .insert(raw)
        }

        // Transcription can take most of the lease; renew it for the cleanup call.
        record.processingUntil = Date().addingTimeInterval(Self.leaseDuration)
        try? history.update(record)

        let cleanupError: DictationError
        do throws(DictationError) {
            let cleaned = try await client.cleanup(transcript: raw, systemPrompt: settings.effectivePrompt)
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
