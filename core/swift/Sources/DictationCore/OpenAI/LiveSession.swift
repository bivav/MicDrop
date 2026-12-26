import Foundation

/// What the apps and OpenAI say to each other for words that come while they are being said.
public enum LiveSession {
    /// The sound: 16 bit, mono, this many times a second.
    public static let rate = 24_000
    /// Bytes sent at once: a tenth of a second.
    public static let piece = 4_800

    /// Said in Hindi and Nepali too, but written in English. Without these the model writes them in Hindi letters.
    private static let english = """
        mic drop, meeting, cancel, message, call, video, reel, post, story, event, ticket, webinar, session, link, email, WhatsApp, Instagram, YouTube, \
        Zoom, app, website, online, payment, amount, invoice, account, bank, order, booking, office, team, client, plan, project, design, \
        poster, script, edit, upload, download, send, share, group, number, time, date, phone, laptop, computer, English, Hindi, Nepali, please, \
        sorry, thank you, okay, update, check, start, stop, change, problem, idea, free, late, ready, confirm, week, month, minute
        """.components(separatedBy: ", ")

    public static func url(server: URL) -> URL {
        var parts = URLComponents(url: server.appendingPathComponent("realtime"), resolvingAgainstBaseURL: false)!
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        parts.queryItems = [URLQueryItem(name: "intent", value: "transcription")]
        return parts.url!
    }

    /// "low" because the fastest setting often gets the first word wrong. English is only a hint: it still hears other languages.
    public static func settings(words: [String] = []) -> [String: Any] {
        let safe = words.filter { $0.rangeOfCharacter(from: CharacterSet(charactersIn: "<>").union(.newlines)) == nil }
        return ["type": "session.update", "session": ["type": "transcription", "audio": ["input": [
            "format": ["type": "audio/pcm", "rate": rate],
            "transcription": ["model": "gpt-live-transcribe", "prompt": TranscriptionHint.default, "keywords": english + safe, "languages": ["en"], "delay": "low"],
            "turn_detection": NSNull(),
        ]]]]
    }

    public static func sound(_ data: Data) -> [String: Any] { ["type": "input_audio_buffer.append", "audio": data.base64EncodedString()] }

    /// Nothing more is said.
    public static var end: [String: Any] { ["type": "input_audio_buffer.commit"] }

    public enum Event: Equatable { case more(String), whole(String), problem, other }

    public static func event(in message: String) -> Event {
        guard let event = try? JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any] else { return .other }
        switch event["type"] as? String {
        case "conversation.item.input_audio_transcription.delta": return .more(event["delta"] as? String ?? "")
        case "conversation.item.input_audio_transcription.completed": return .whole(event["transcript"] as? String ?? "")
        case "conversation.item.input_audio_transcription.failed", "error": return .problem
        default: return .other
        }
    }
}
