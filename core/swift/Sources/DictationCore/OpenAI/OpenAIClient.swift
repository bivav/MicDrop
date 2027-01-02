import Foundation

public enum DictationError: Error, Equatable {
    case missingAPIKey, invalidAPIKey, network(String), timeout, server(Int), emptyResponse
    /// The OpenAI account has no credit left, or reached the limit its owner set.
    case noCredit, spendLimit
    /// Too many requests, or OpenAI is overloaded.
    case busy
    /// The key works, but may not use the models.
    case notAllowed
    case unsupportedPlace

    public var chipText: String {
        switch self {
        case .missingAPIKey: Strings.Message.addKey
        case .invalidAPIKey: Strings.Message.keyRejected
        case .network: Strings.Message.offlineSaved
        case .timeout: Strings.Message.slowSaved
        case .server: Strings.Message.errorSaved
        case .emptyResponse: Strings.Message.nothingHeard
        case .noCredit: Strings.Message.noCreditSaved
        case .spendLimit: Strings.Message.spendLimitSaved
        case .busy: Strings.Message.busySaved
        case .notAllowed: Strings.Message.keyNotAllowed
        case .unsupportedPlace: Strings.Message.unsupportedPlace
        }
    }
}

public struct OpenAIClient: Sendable {
    private let secrets: SecretStore
    private let session: URLSession
    private let transcriptionModel: String
    private let cleanupModel: String
    private let baseURL: URL

    public init(secrets: SecretStore, session: URLSession = .openAI,
                transcriptionModel: String = "gpt-transcribe", cleanupModel: String = "gpt-6-luna",
                baseURL: URL = URL(string: "https://api.openai.com/v1")!) {
        self.secrets = secrets
        self.session = session
        self.transcriptionModel = transcriptionModel
        self.cleanupModel = cleanupModel
        self.baseURL = baseURL
    }

    /// How long to wait for a transcript: 15 s, and 1 s more for every 5 s of speech (about 8 KB a second).
    static func transcriptionTimeout(audioBytes: Int) -> TimeInterval { 15 + TimeInterval(audioBytes / 40_000) }

    /// How long to wait for a message of `length` characters; the reply is about as long.
    static func chatTimeout(length: Int) -> TimeInterval { 8 + TimeInterval(length / 250) }

    /// `names`: see `SpokenNames`. `languages`: what can be spoken, or none to leave it open. When OpenAI refuses the request, it is sent
    /// again without the languages, and then without the names: no dictation is lost to a hint.
    public func transcribe(audioFile: URL, mimeType: String, names: [String] = [], languages: [String] = []) async throws(DictationError) -> String {
        let audio: Data
        do { audio = try Data(contentsOf: audioFile) } catch { throw .network(error.localizedDescription) }
        var names = SpokenNames.clean(names), languages = languages
        while true {
            do {
                return try await transcribe(audio, mimeType: mimeType, names: names, languages: languages)
            } catch {
                guard error == .server(400), !names.isEmpty || !languages.isEmpty else { throw error }
                if languages.isEmpty { names = [] } else { languages = [] }
            }
        }
    }

    private func transcribe(_ audio: Data, mimeType: String, names: [String], languages: [String]) async throws(DictationError) -> String {
        var request = try makeRequest(path: "audio/transcriptions", method: "POST",
                                      timeout: Self.transcriptionTimeout(audioBytes: audio.count))
        let boundary = "Boundary-\(UUID().uuidString)"
        let ext = mimeType.contains("webm") ? "webm" : "m4a"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", transcriptionModel)
        field("response_format", "json")
        field("prompt", TranscriptionHint.default)
        for name in names { field("keywords[]", name) }
        for language in languages { field("languages[]", language) }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.\(ext)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(audio)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let data = try await send(request, body: body)
        guard let decoded = try? JSONDecoder().decode(TranscriptionResponse.self, from: data) else { throw .emptyResponse }
        return decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func cleanup(transcript: String, systemPrompt: String, timeout: TimeInterval? = nil) async throws(DictationError) -> String {
        try await chat(system: systemPrompt, user: CleanupPrompt.userMessage(for: transcript),
                       length: transcript.count, timeout: timeout)
    }

    /// What Raw types. Only how English words in Nepali letters are spelled is asked for, and by rules when there is no answer in time.
    public func asSaid(_ said: LanguageCommand.Parsed, names: [String] = []) async -> String { await spelled(said, names: names) ?? said.asSaid }

    /// The same, or nil without an answer, for who can ask again.
    public func spelled(_ said: LanguageCommand.Parsed, names: [String] = []) async -> String? {
        guard said.needsSpelling else { return said.asSaid }
        do { return said.asSaid(spelled: try await cleanup(transcript: said.text, systemPrompt: SpokenNames.told(Prompts.letters, names))) }
        catch { return error == .emptyResponse ? said.asSaid : nil } // no English word in it
    }

    /// Proofreads a message: fixes spelling, grammar and punctuation only (see `ProofreadPrompt`).
    public func proofread(_ text: String, timeout: TimeInterval? = nil) async throws(DictationError) -> String {
        try await chat(system: ProofreadPrompt.system, user: ProofreadPrompt.userMessage(for: text),
                       length: text.count, timeout: timeout)
    }

    /// Rewrites a message, saying the same: nicer or shorter. `names` only count for what was said: typed ones are right already.
    public func rewrite(_ text: String, as rewrite: Rewrite, isSpoken: Bool = false, script: OutputScript? = nil, names: [String] = [],
                        timeout: TimeInterval? = nil) async throws(DictationError) -> String {
        try await chat(system: SpokenNames.told(rewrite.prompt(isSpoken: isSpoken, script: script), isSpoken ? names : []),
                       user: PolishPrompt.userMessage(for: text), length: text.count, timeout: timeout)
    }

    /// Carries out an order (see `SpokenOrder`). `heard`: the whole sentence, with "mic drop", so that an ordinary one can be told from an
    /// order. `text`: everything in the box.
    /// `saidBefore`, `isWhole`: see `SpokenOrder.user`.
    public func carryOut(_ heard: String, on text: String, saidBefore: String = "", isWhole: Bool = true, writesIn: WritingLanguage? = nil, names: [String] = [],
                         timeout: TimeInterval? = nil) async throws(DictationError) -> SpokenOrder.Result {
        // Something new can be much longer than the order
        let reply = try await chat(system: SpokenOrder.system(writesIn: writesIn, names: names), user: SpokenOrder.user(heard, on: text, saidBefore: saidBefore, isWhole: isWhole),
                                   length: max(Self.shortestOrder, heard.count + text.count), timeout: timeout, form: SpokenOrder.Form(hasText: !text.isEmpty))
        guard let result = SpokenOrder.result(in: reply, isEmptyBox: text.isEmpty) else { throw .emptyResponse }
        if SpokenOrder.isEcho(result.text, of: heard, after: saidBefore) { return SpokenOrder.Result(place: .dictation) }
        guard !EnglishLetters.missing(in: text), !SpokenOrder.asksForLetters(heard) else { return result }
        return SpokenOrder.Result(place: result.place, text: EnglishLetters.evened(result.text))
    }

    private static let shortestOrder = 1500

    /// `length`: characters in the message itself. The reply is about as long, so its limit and the wait grow with it. The limit
    /// is twice that: a letter of Punjabi or Kannada can take more than one token, and a translation can be longer.
    private func chat(system: String, user: String, length: Int,
                      timeout: TimeInterval?, form: SpokenOrder.Form? = nil) async throws(DictationError) -> String {
        var request = try makeRequest(path: "chat/completions", method: "POST",
                                      timeout: timeout ?? Self.chatTimeout(length: length))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: Data
        do { body = try Self.chatBody(model: cleanupModel, system: system, user: user, length: 2 * length, form: form) }
        catch { throw .network(error.localizedDescription) }
        guard let reply = Self.reply(in: try await send(request, body: body)) else { throw .emptyResponse }
        return reply
    }

    static func chatBody(model: String, system: String, user: String, length: Int, form: SpokenOrder.Form? = nil) throws -> Data {
        try JSONEncoder().encode(ChatRequest(
            model: model, messages: [.init(role: "system", content: system), .init(role: "user", content: user)],
            maxCompletionTokens: max(400, length), responseFormat: form))
    }

    /// Nil when there is none, or when it was cut off: a whole text is never replaced with part of one.
    static func reply(in data: Data) -> String? {
        guard let choice = (try? JSONDecoder().decode(ChatResponse.self, from: data))?.choices.first,
              let content = choice.message.content, choice.finishReason != "length" else { return nil }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reading the list of models works without credit, so this also asks for a word (a tiny part of a cent).
    public func validateKey() async throws(DictationError) {
        let request = try makeRequest(path: "models", method: "GET", timeout: 10)
        _ = try await send(request, body: nil)
        do throws(DictationError) {
            _ = try await chat(system: "Reply with OK.", user: "OK", length: 2, timeout: 10)
        } catch .emptyResponse {} // it answered: the key works
    }

    // MARK: - Private

    private func makeRequest(path: String, method: String, timeout: TimeInterval) throws(DictationError) -> URLRequest {
        let key: String?
        do { key = try secrets.read() } catch { throw .missingAPIKey }
        guard let key, !key.isEmpty else { throw .missingAPIKey }
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func send(_ request: URLRequest, body: Data?) async throws(DictationError) -> Data {
        let data: Data
        let response: URLResponse
        do {
            if let body {
                (data, response) = try await session.upload(for: request, from: body)
            } else {
                (data, response) = try await session.data(for: request)
            }
        } catch let error as URLError {
            throw error.code == .timedOut ? .timeout : .network(error.localizedDescription)
        } catch {
            throw .network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw .network("Invalid response") }
        switch http.statusCode {
        case 200..<300: return data
        default: throw Self.refusal(status: http.statusCode, body: data)
        }
    }

    /// See developers.openai.com/api/docs/guides/error-codes.
    static func refusal(status: Int, body: Data) -> DictationError {
        let error = (try? JSONDecoder().decode(ErrorResponse.self, from: body))?.error
        let code = error?.code ?? error?.type ?? ""
        switch status {
        case 401: return .invalidAPIKey
        case 429 where code.hasSuffix("spend_limit_exceeded"): return .spendLimit
        case 429 where error?.type == "insufficient_quota" || code == "insufficient_quota"
            || code == "credit_balance_exhausted" || code.hasPrefix("billing_"): return .noCredit
        case 429, 503: return .busy
        case 403 where code.hasPrefix("unsupported_country"): return .unsupportedPlace
        case 403, 404: return .notAllowed
        default: return .server(status)
        }
    }

    private struct ErrorResponse: Decodable {
        struct Details: Decodable { let type, code: String? }
        let error: Details
    }

    private struct Message: Codable { let role: String; let content: String }
    private struct TranscriptionResponse: Decodable { let text: String }
    private struct ChatRequest: Encodable {
        let model: String
        let messages: [Message]
        let reasoningEffort = "none"
        let verbosity = "low"
        let store = false
        let maxCompletionTokens: Int
        /// Left out when it is nil.
        let responseFormat: SpokenOrder.Form?
        enum CodingKeys: String, CodingKey {
            case model, messages, verbosity, store
            case reasoningEffort = "reasoning_effort"
            case maxCompletionTokens = "max_completion_tokens"
            case responseFormat = "response_format"
        }
    }
    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Msg: Decodable { let content: String? }
            let message: Msg
            let finishReason: String?
            enum CodingKeys: String, CodingKey { case message, finishReason = "finish_reason" }
        }
        let choices: [Choice]
    }
}
