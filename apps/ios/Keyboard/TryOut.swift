#if DEBUG && targetEnvironment(simulator)
import DictationCore
import Foundation

/// Trying the keyboard in the simulator without an OpenAI key: made-up answers from inside the app, so nothing is sent
/// and nothing costs money. With a key in the app, OpenAI is asked as always. Not in the app that goes on an iPhone.
enum TryOut {
    static var isOn: Bool { (try? KeychainStore.shared().read()) == nil }

    static var client: OpenAIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MadeUpAnswers.self]
        return OpenAIClient(secrets: MadeUpKey(), session: URLSession(configuration: configuration))
    }

    /// A word for every 0.28 s of sound.
    final class Line: LiveLine, @unchecked Sendable {
        @MainActor var onText: (@MainActor (String) -> Void)?
        @MainActor private var bytes = 0
        private let words = TryOut.spoken.split(separator: " ")
        func open() {}
        func add(_ sound: Data) {
            Task { @MainActor in
                bytes += sound.count
                onText?(words.prefix(bytes / (LiveSession.rate * 2 * 28 / 100)).joined(separator: " "))
            }
        }
        func finish() async -> (text: String, isWhole: Bool) {
            try? await Task.sleep(for: .seconds(MadeUpAnswers.wait / 4))
            return (TryOut.spoken, true)
        }
        func close() {}
    }

    private struct MadeUpKey: SecretStore {
        func read() throws -> String? { "made-up" }
        func write(_ value: String) throws {}
        func delete() throws {}
    }

    /// What was "said", and how each style writes it.
    static func answer(to body: String, isAudio: Bool) -> String {
        if isAudio { return said ?? spoken }
        if body.contains("You carry out one spoken order") { return order(in: body) }
        if body.contains(spoken), let language = translated.keys.first(where: { body.contains("Output language: \($0),") }) { return translated[language] ?? "" }
        if body.contains("Output language: NEPALI") { return body.contains("You tidy up") ? "मलाई भोलि phone गर है।" : "भोलि phone गर" }
        if body.contains("Output language: ENGLISH"), text(in: body) == "malai bholi phone gara hai" { return body.contains("You tidy up") ? "Call me tomorrow, okay?" : "Give me a call tomorrow, okay?" }
        if body.contains("You proofread a chat message") { return polished(text(in: body), leaving: shorthand) }
        if body.contains("You polish a message") {
            let text = text(in: body), further = next(polish, for: text)
            return further == text ? polished(text) : further
        }
        if body.contains("You tidy up a chat message") {
            let text = text(in: body), tidy = next(balanced, for: text)
            return tidy == text ? polished(text, leaving: shorthand) : tidy
        }
        if body.contains("level: BALANCED") { return "And tell me which place you like, and I'll book it." }
        return "Tell me which place you like and I'll book it."
    }

    /// What was "said" instead, to try an order: `xcrun simctl spawn booted defaults write <app group> tryOutSays "Mic drop, …"`.
    nonisolated(unsafe) static var says: String?
    private static var said: String? { says ?? UserDefaults.appGroup?.string(forKey: "tryOutSays") }

    private static func order(in body: String) -> String {
        let text = text(in: body), order = said?.lowercased() ?? ""
        func answer(_ place: SpokenOrder.Place, _ text: String = "") -> String {
            (try? JSONEncoder().encode(["place": place.rawValue, "text": text])).map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
        if order.contains("nice keyboard") { return answer(.dictation) }
        if order.contains("go back") { return answer(.undo) }
        if order.contains("bring it again") { return answer(.redo) }
        if order.contains("something odd") { return "no answer to an order" }
        if order.contains("send") { return answer(.cannot) }
        if order.contains("write") { return answer(.replace, "Sorry, I'm busy today. How about tomorrow?") }
        if text.isEmpty { return answer(.noText) }
        if order.contains("english") { return answer(.replace, english[text] ?? "Call me tomorrow, okay?") }
        if order.contains("formal") { return answer(.replace, formal[text] ?? polished(text)) }
        return answer(.replace, polished(text))
    }

    private static let english = ["kal milte hain, 6 baje": "See you tomorrow at 6."]
    private static let formal = ["hey can u send me the files": "Could you please send me the files?"]

    private static func text(in body: String) -> String {
        guard let end = body.range(of: "\n</text>", options: .backwards),
              let start = body.range(of: "<text>\n", options: .backwards, range: body.startIndex..<end.lowerBound) else { return "" }
        return String(body[start.upperBound..<end.lowerBound])
    }

    private static let words = ["pls": "please", "u": "you", "ur": "your", "r": "are", "abt": "about", "til": "until", "tmrw": "tomorrow",
                                "wensday": "Wednesday", "im": "I'm", "i": "I", "ill": "I'll", "dont": "don't", "cant": "can't", "teh": "the",
                                "thx": "thanks", "plz": "please", "thats": "that's", "whats": "what's", "no": "no"]

    /// Not mistakes: Fix leaves them.
    private static let shorthand: Set = ["pls", "u", "ur", "r", "abt", "til", "tmrw", "thx", "plz"]

    /// One step further for what is "said" here, or the same text when there is no next step.
    private static func next(_ steps: [String: String], for text: String) -> String {
        guard let step = steps.keys.filter({ text.contains($0) }).max(by: { $0.count < $1.count }) else { return text }
        return text.replacingOccurrences(of: step, with: steps[step] ?? step)
    }

    static let spoken = "um and tell me like which place you like and ill book it"
    static let translated = [
        "ENGLISH": "And tell me which place you like, and I'll book it.", "HINGLISH": "Aur batana kaunsi jagah pasand hai, phir book karte hain.",
        "HINDI": "और बताना कौन सी जगह पसंद है, फिर book करते हैं।", "NEPALI": "अनि कुन ठाउँ मन पर्छ भन है, म book गर्छु।",
        "ROMANIZED NEPALI": "Ani kun thau man parcha bhana hai, ma book garchu.",
        "PUNJABI": "ਤੇ ਦੱਸੀਂ ਕਿਹੜੀ ਜਗ੍ਹਾ ਪਸੰਦ ਹੈ, ਫਿਰ book ਕਰਦੇ ਹਾਂ।", "KANNADA": "ಯಾವ ಜಾಗ ಇಷ್ಟ ಅಂತ ಹೇಳು, ನಾನು book ಮಾಡ್ತೀನಿ.",
        "JAPANESE": "どこがいいか教えて。予約しておくね。",
    ]
    private static let balanced = [
        spoken: "And tell me which place you like, and I'll book it.",
        "um so can you maybe send me the files from yesterday": "Can you maybe send me the files from yesterday?",
        corrected: "OK, so the meeting is at 11:15 on Friday.",
    ]
    private static let corrected = "ok so the meeting is at 10:30, no wait, 11:15 on friday"
    private static let polish = [
        spoken: "Tell me which place you like and I'll book it.",
        "And tell me which place you like, and I'll book it.": "Tell me which place you like and I'll book it.",
        "Tell me which place you like and I'll book it.": "Let me know which place you like, and I'll book it for us.",
        "Let me know which place you like, and I'll book it for us.": "Let me know which place you'd prefer, and I'll take care of the booking.",
        "um so can you maybe send me the files from yesterday": "Can you send me the files from yesterday?",
        "Can you maybe send me the files from yesterday?": "Could you send me the files from yesterday?",
        "Can you send me the files from yesterday?": "Could you send me the files from yesterday?",
        "Could you send me the files from yesterday?": "Could you please send me the files from yesterday when you have a moment?",
        corrected: "The meeting is at 11:15 on Friday.",
        "OK, so the meeting is at 11:15 on Friday.": "The meeting is at 11:15 on Friday.",
        "The meeting is at 11:15 on Friday.": "Our meeting is on Friday at 11:15.",
    ]

    /// Not what OpenAI writes: a few words made right, so there is something to see.
    private static func polished(_ text: String, leaving kept: Set<String> = []) -> String {
        if text == "yes pls, how abt wensday at 6, im at work til 5" { return "Yes please! How about Wednesday at 6? I'm at work until 5." }
        var starts = true
        let tidy = text.split(separator: " ", omittingEmptySubsequences: true).map { word -> String in
            let core = word.trimmingCharacters(in: .punctuationCharacters)
            var new = (kept.contains(core.lowercased()) ? nil : words[core.lowercased()]).map { word.replacingOccurrences(of: core, with: $0) } ?? String(word)
            if starts { new = new.prefix(1).uppercased() + new.dropFirst() }
            starts = new.last.map { ".!?".contains($0) } ?? false
            return new
        }.joined(separator: " ")
        return tidy.last.map { ".!?".contains($0) } == true ? tidy : tidy + "."
    }
}

final class MadeUpAnswers: URLProtocol {
    /// Seconds: about as long as OpenAI takes. Tests don't wait.
    nonisolated(unsafe) static var wait = 1.6
    /// How often something was asked.
    nonisolated(unsafe) static var asked = 0
    /// The last question to the model, with its rules.
    nonisolated(unsafe) static var question = ""
    /// There is no connection.
    nonisolated(unsafe) static var isOffline = false
    /// Instead of what `TryOut` would answer.
    nonisolated(unsafe) static var answer: String?
    /// For the next questions, one after another, each after its own time. They are answered beside each other.
    nonisolated(unsafe) static var answers: [(text: String, wait: Double)] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.asked += 1
        guard Self.answers.isEmpty else {
            let next = Self.answers.removeFirst()
            nonisolated(unsafe) let this = self
            return Thread.detachNewThread {
                Thread.sleep(forTimeInterval: next.wait)
                this.reply(next.text)
            }
        }
        Thread.sleep(forTimeInterval: Self.wait)
        reply(Self.answer)
    }

    private func reply(_ given: String?) {
        if Self.isOffline { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        let isAudio = request.url?.path.hasSuffix("transcriptions") == true
        struct Chat: Decodable { struct Message: Decodable { let content: String }; let messages: [Message] }
        let body = isAudio ? "" : (try? JSONDecoder().decode(Chat.self, from: sent()))?.messages.map(\.content).joined(separator: "\n") ?? ""
        if !isAudio { Self.question = body }
        let answer = given ?? TryOut.answer(to: body, isAudio: isAudio)
        let reply: [String: Any] = isAudio ? ["text": answer] : ["choices": [["message": ["content": answer], "finish_reason": "stop"]]]
        guard let url = request.url, let data = try? JSONSerialization.data(withJSONObject: reply),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func sent() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data(), part = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&part, maxLength: part.count), count > 0 { data.append(contentsOf: part[..<count]) }
        return data
    }
}
#endif
