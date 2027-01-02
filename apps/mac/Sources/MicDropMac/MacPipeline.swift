import DictationCore
import Foundation

/// What came out of a recording.
enum MacOutcome: Equatable, Sendable {
    case type(String)
    /// "Mic drop, …": what the order gave, the text it was about, and the words that were said before it. Those are part of what
    /// the order wrote, and still have to be typed when it wrote nothing.
    case did(CommandResult, on: Material, saidBefore: String)
    /// Only "mic drop", after these words: the order comes next.
    case called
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
    /// The same for an app that doesn't say what is in its box, by selecting and copying all of it. Asked only when the order needs a text.
    var harder: @MainActor @Sendable () async -> Material? = { nil }

    /// `heard`: what was heard while it was said, so the recording isn't sent. `isTyped`: the words before an order are in the box already.
    /// `isCalled`: "mic drop" was all that was said right before this, so this is the order.
    func process(_ id: UUID, heard known: String? = nil, isTyped: Bool = false, isCalled: Bool = false) async -> MacOutcome {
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
            guard let heard = if let known { known } else { try await hear(record) }, !heard.isEmpty else { save(.empty); return .nothing }
            let raw = Dashes.removed(from: heard)
            record.raw = raw
        } catch {
            save(.transcribeFailed, error)
            return .failed(error)
        }
        let raw = record.raw ?? ""
        if let call = Trigger.call(in: raw) ?? (isCalled ? Trigger.Call(after: raw) : nil) {
            async let cleaned = isTyped || call.before.isEmpty ? "" : clean(call.before)
            var about = await material()
            let before = await cleaned
            if Trigger.command(in: call.sentence)?.isBlank ?? true {
                save(.done)
                return .called
            }
            do throws(DictationError) {
                var result = try await carryOut(call.sentence, on: about, saidBefore: before)
                if result.place == .noText, about.refusal == nil, let found = await harder() {
                    about = found
                    result = try await carryOut(call.sentence, on: about, saidBefore: before)
                }
                if result.place != .dictation {
                    record.cleaned = result.text.isEmpty || result.place == .cannot ? nil : result.text
                    save(.done)
                    return .did(result, on: about, saidBefore: before)
                }
                if isTyped {
                    save(.done)
                    return .type(LiveWords.shown(call.sentence)) // the rest of it, as it was said
                }
            } catch {
                save(.transcribeFailed, error) // keeps the recording, for "Try the last one again"
                return .failed(error)
            }
        }
        let text = await clean(raw)
        record.cleaned = text
        save(.done)
        return .type(text)
    }

    /// Nil when there is no sound in the recording.
    private func hear(_ record: DictationRecord) async throws(DictationError) -> String? {
        let file = history.audioURL(for: record.id)
        guard record.mimeType == Recorder.mimeType else { return try await client.transcribe(audioFile: file, mimeType: record.mimeType, names: Trigger.hints + words) } // from an older MicDrop
        guard let copy = try M4A.copy(of: file) else { return nil }
        defer { try? FileManager.default.removeItem(at: copy) }
        return try await client.transcribe(audioFile: copy, mimeType: "audio/mp4", names: Trigger.hints + words)
    }

    /// `heard`: with "mic drop". `saidBefore`: what was said before that, as it is written.
    func carryOut(_ heard: String, on about: Material, saidBefore: String = "") async throws(DictationError) -> CommandResult {
        if Trigger.command(in: heard)?.isBlank ?? true { return CommandResult(place: .cannot, text: MacText.Order.empty) }
        if let refusal = about.refusal { return CommandResult(place: .cannot, text: refusal) }
        if about.text.count > CommandClient.longest { return CommandResult(place: .cannot, text: MacText.Order.tooLong) }
        var result = try await commands.run(heard, on: about, saidBefore: saidBefore, words: words, choices: choices)
        result.text = Dashes.removed(from: result.text)
        if result.text.isEmpty, [.replace, .add, .clipboard].contains(result.place) {
            guard about.with(saidBefore).isBlank else { throw .emptyResponse }
            return CommandResult(place: .noText, text: "") // "write a better one", and there is nothing yet
        }
        if SpokenOrder.isEcho(result.text, of: heard, after: saidBefore) { return CommandResult(place: .dictation, text: "") }
        // Hindi and Nepali are in English letters here, unless they ask for others. The AI forgets that now and then
        let isHindi = { (text: String) in text.unicodeScalars.contains { (0x900...0x97F).contains($0.value) } }
        if isHindi(result.text), !isHindi(about.text), !isHindi(heard), !["devanagari", "letters", "script", "lipi"].contains(where: heard.lowercased().contains),
           let again = try? await client.cleanup(transcript: result.text, systemPrompt: MacPrompt.respell), !again.isEmpty {
            result.text = Dashes.removed(from: EnglishLetters.spellOut(again))
        }
        return result
    }

    /// Never fails: without the clean-up, the words are typed as they were heard.
    func clean(_ raw: String) async -> String {
        guard var text = try? await client.cleanup(transcript: raw, systemPrompt: MacPrompt.text(words: words, choices: choices)), !text.isEmpty
        else { return Dashes.removed(from: EnglishLetters.spellOut(raw)) }
        if EnglishLetters.missing(in: text), let again = try? await client.cleanup(transcript: text, systemPrompt: MacPrompt.respell), !again.isEmpty {
            text = again
        }
        return Dashes.removed(from: EnglishLetters.spellOut(text))
    }
}
