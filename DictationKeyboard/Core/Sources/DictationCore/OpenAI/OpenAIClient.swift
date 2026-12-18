import Foundation

public enum DictationError: Error, Equatable {
    case missingAPIKey, invalidAPIKey, network(String), timeout, server(Int), emptyResponse

    public var chipText: String {
        switch self {
        case .missingAPIKey: "Add your OpenAI key in the app"
        case .invalidAPIKey: "OpenAI key rejected — update it in the app"
        case .network: "No connection — saved to History"
        case .timeout: "OpenAI is slow — saved to History"
        case .server: "OpenAI error — saved to History"
        case .emptyResponse: "Didn't catch that"
        }
    }
}

public struct OpenAIClient: Sendable {
    private let secrets: SecretStore
    private let session: URLSession
    private let transcriptionModel: String
    private let cleanupModel: String
    private let baseURL: URL

    public init(secrets: SecretStore, session: URLSession = .shared,
                transcriptionModel: String = "gpt-4o-mini-transcribe", cleanupModel: String = "gpt-4o-mini",
                baseURL: URL = URL(string: "https://api.openai.com/v1")!) {
        self.secrets = secrets
        self.session = session
        self.transcriptionModel = transcriptionModel
        self.cleanupModel = cleanupModel
        self.baseURL = baseURL
    }

    public func transcribe(audioFile: URL, mimeType: String, timeout: TimeInterval = 15) async throws(DictationError) -> String {
        var request = try makeRequest(path: "audio/transcriptions", method: "POST", timeout: timeout)
        let audio: Data
        do { audio = try Data(contentsOf: audioFile) } catch { throw .network(error.localizedDescription) }
        let boundary = "Boundary-\(UUID().uuidString)"
        let ext = mimeType.contains("webm") ? "webm" : "m4a"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", transcriptionModel)
        field("response_format", "text")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.\(ext)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(audio)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let data = try await send(request, body: body)
        return (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func cleanup(transcript: String, systemPrompt: String, timeout: TimeInterval = 8) async throws(DictationError) -> String {
        var request = try makeRequest(path: "chat/completions", method: "POST", timeout: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload = ChatRequest(
            model: cleanupModel, temperature: 0.2, store: false,
            messages: [.init(role: "system", content: systemPrompt),
                       .init(role: "user", content: CleanupPrompt.userMessage(for: transcript))])
        let body: Data
        do { body = try JSONEncoder().encode(payload) } catch { throw .network(error.localizedDescription) }
        let data = try await send(request, body: body)
        guard let response = try? JSONDecoder().decode(ChatResponse.self, from: data),
              let content = response.choices.first?.message.content else { throw .emptyResponse }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func validateKey() async throws(DictationError) {
        let request = try makeRequest(path: "models", method: "GET", timeout: 10)
        _ = try await send(request, body: nil)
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
        case 401: throw .invalidAPIKey
        default: throw .server(http.statusCode)
        }
    }

    private struct Message: Codable { let role: String; let content: String }
    private struct ChatRequest: Encodable {
        let model: String; let temperature: Double; let store: Bool; let messages: [Message]
    }
    private struct ChatResponse: Decodable {
        struct Choice: Decodable { struct Msg: Decodable { let content: String? }; let message: Msg }
        let choices: [Choice]
    }
}
