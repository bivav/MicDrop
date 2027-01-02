import DictationCore
import Foundation

/// What came out of a recording.
enum MacOutcome: Equatable, Sendable {
    case type(String)
    /// It couldn't be looked at again, so what was written along stays as it is.
    case leave
    /// "Mic drop, …": what the order gave, and the text it was about.
    case did(CommandResult, on: Material)
    case nothing, failed(DictationError)
}

/// A saved recording to the text to type, or to an order that is carried out. Like MicDrop's own, but words such as "in Hindi" are only words here (on a
/// phone they pick हिंदी letters), and the answer is always in English letters.
struct MacPipeline: Sendable {
    let client: OpenAIClient
    let history: HistoryStore
    let commands: CommandClient
    let words: [String]
    var choices = Choices()
    /// Finds the text an order is about. Asked only after "mic drop" was heard.
    let material: @MainActor @Sendable () async -> Material

    /// `soFar`: what was written along by the time it is heard, when the answer takes the place of that. The text is all of it then.
    func process(_ id: UUID, soFar: (@MainActor @Sendable () async -> BoxText?)? = nil) async -> MacOutcome {
        // Longer than any request may take, so nothing starts the same one twice.
        guard var record = try? history.lease(id, until: Date().addingTimeInterval(300), now: Date()) else { return .nothing }
        func save(_ status: DictationRecord.Status, _ error: DictationError? = nil) {
            record.status = status
            record.lastError = error?.macText
            record.processingUntil = nil
            try? history.update(record)
            if status == .done || status == .empty { try? history.deleteAudio(for: id) }
        }
        do throws(DictationError) {
            guard let heard = try await hear(record), !heard.isEmpty else { save(.empty); return .nothing }
            let raw = Dashes.removed(from: heard)
            record.raw = raw
        } catch {
            save(.transcribeFailed, error)
            return .failed(error)
        }
        let raw = record.raw ?? ""
        if Trigger.command(in: raw) != nil {
            let about = await material()
            do throws(DictationError) {
                let result = try await carryOut(raw, on: about)
                if result.place != .dictation {
                    record.cleaned = result.text.isEmpty || result.place == .cannot ? nil : result.text
                    save(.done)
                    return .did(result, on: about)
                }
            } catch {
                save(.transcribeFailed, error) // keeps the recording, for "Try the last one again"
                return .failed(error)
            }
        }
        let text: String
        if let soFar {
            let before = await soFar(), all = [before?.said ?? "", raw].filter { !$0.isBlank }.joined(separator: " ")
            record.raw = all
            let whole = await tryToClean(all, written: before?.written ?? "")
            // Only "um" and "hmm": whoever thinks aloud next to a box didn't mean to write that
            let isNothing = whole?.isEmpty == true && all.split(whereSeparator: \.isWhitespace).count < 6
            if isNothing, before == nil { save(.empty); return .nothing }
            if let whole, !whole.isEmpty || isNothing { text = whole } else if let before {
                record.cleaned = before.written
                save(.done)
                return .leave
            } else { text = Dashes.removed(from: EnglishLetters.spellOut(raw)) }
        } else { text = await clean(raw) }
        record.cleaned = text
        save(.done)
        return .type(text)
    }

    /// Nil when there is no sound in the recording.
    private func hear(_ record: DictationRecord) async throws(DictationError) -> String? {
        let file = history.audioURL(for: record.id)
        guard record.mimeType == Recorder.mimeType else { return try await client.transcribe(audioFile: file, mimeType: record.mimeType, names: words) } // from an older MicDrop
        guard let copy = try M4A.copy(of: file) else { return nil }
        defer { try? FileManager.default.removeItem(at: copy) }
        return try await client.transcribe(audioFile: copy, mimeType: "audio/mp4", names: words)
    }

    /// `heard`: the whole sentence, with "mic drop".
    func carryOut(_ heard: String, on about: Material) async throws(DictationError) -> CommandResult {
        if Trigger.command(in: heard)?.isBlank ?? true { return CommandResult(place: .cannot, text: MacText.Order.empty) }
        if let refusal = about.refusal { return CommandResult(place: .cannot, text: refusal) }
        if about.text.count > CommandClient.longest { return CommandResult(place: .cannot, text: MacText.Order.tooLong) }
        var result = try await commands.run(heard, on: about, words: words, choices: choices)
        result.text = Dashes.removed(from: result.text)
        if result.text.isEmpty, result.place == .clipboard || result.place == .replace && about.kind == .nothing { throw .emptyResponse }
        return result
    }

    /// Never fails: without the clean-up, the words are typed as they were heard.
    func clean(_ raw: String) async -> String {
        if let text = await tryToClean(raw), !text.isEmpty { return text }
        return Dashes.removed(from: EnglishLetters.spellOut(raw))
    }

    /// Nil when it didn't work. Empty when nothing is left of it.
    func tryToClean(_ raw: String, written: String = "") async -> String? {
        guard var text = try? await client.cleanup(transcript: raw, systemPrompt: MacPrompt.text(words: words, choices: choices, written: written)) else { return nil }
        if EnglishLetters.missing(in: text), let again = try? await client.cleanup(transcript: text, systemPrompt: MacPrompt.respell), !again.isEmpty {
            text = again
        }
        return Dashes.removed(from: EnglishLetters.spellOut(text))
    }
}
