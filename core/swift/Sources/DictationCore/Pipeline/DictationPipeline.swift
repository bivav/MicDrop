import Foundation

public enum PipelineOutcome: Equatable, Sendable {
    case insert(String), nothing, failed(DictationError)
    /// "Mic drop, …", and what was said before it. The keyboard carries it out, see `SpokenOrder`.
    case order(Trigger.Call)
}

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
    /// cleanup. `heard`: what was heard while it was said, so the recording isn't sent as well. `takesOrders`: there is a box that an order
    /// can be about. Without one, or when it is processed again, it is written like everything else that was said. `isCalled`: "mic drop" was
    /// all that was said right before this, so this is the order.
    public func process(_ id: UUID, heard: String? = nil, takesOrders: Bool = false, isCalled: Bool = false) async -> PipelineOutcome {
        let audio = history.audioURL(for: id)
        let audioBytes = (try? audio.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let lease = OpenAIClient.transcriptionTimeout(audioBytes: audioBytes) + Self.leaseMargin
        guard let stored = history.all().first(where: { $0.id == id }),
              stored.status != .done, stored.status != .empty,
              let leased = try? history.lease(id, until: Date().addingTimeInterval(lease), now: Date())
        else { return .nothing }
        var record = leased
        let storedRaw = record.status == .rawOnly ? record.raw.flatMap { $0.isEmpty ? nil : $0 } : nil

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
                raw = try await client.transcribe(audioFile: audio, mimeType: record.mimeType,
                                                  names: (takesOrders ? Trigger.hints : []) + settings.names, languages: settings.languages)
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
        if takesOrders, let call = Trigger.call(in: raw) ?? (isCalled ? Trigger.Call(after: raw) : nil) {
            // Only its words, for as long as it isn't carried out
            record.status = .rawOnly
            record.processingUntil = nil
            try? history.update(record)
            return .order(call)
        }
        // "… in Nepali" at the end picks the script; the command itself is never typed.
        let command = LanguageCommand.parse(raw)

        if record.rawMode, settings.script(asked: command.script)?.isAlways != true {
            if command.needsSpelling {
                record.processingUntil = Date().addingTimeInterval(OpenAIClient.chatTimeout(length: command.text.count) + Self.leaseMargin)
                try? history.update(record)
            }
            let said = await client.asSaid(command, names: settings.names)
            record.cleaned = said
            record.status = .done
            record.processingUntil = nil
            try? history.update(record)
            try? history.deleteAudio(for: id)
            return .insert(said)
        }

        // Transcription can take most of the lease; renew it for the cleanup call.
        record.processingUntil = Date().addingTimeInterval(OpenAIClient.chatTimeout(length: command.text.count)
                                                                 + Self.leaseMargin)
        try? history.update(record)

        let cleanupError: DictationError
        do throws(DictationError) {
            let cleaned = try await client.cleanup(transcript: command.text,
                                                   systemPrompt: settings.effectivePrompt(script: command.script, isRaw: record.rawMode))
            if !cleaned.isEmpty {
                let cleaned = record.rawMode ? RawText.write(cleaned) : cleaned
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
        return .insert(command.asSaid)
    }

    /// Words that were said before an order, as they are written in the box. When they can't be cleaned up, as they were said.
    public func written(_ said: String, isRaw: Bool) async -> String {
        let command = LanguageCommand.parse(said)
        if isRaw, settings.script(asked: command.script)?.isAlways != true { return command.asSaid }
        let cleaned = try? await client.cleanup(transcript: command.text, systemPrompt: settings.effectivePrompt(script: command.script, isRaw: isRaw))
        return cleaned.flatMap { $0.isEmpty ? nil : $0 } ?? command.asSaid
    }
}
