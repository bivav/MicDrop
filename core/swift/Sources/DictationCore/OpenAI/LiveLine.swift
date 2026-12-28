import Foundation

/// Sound goes in while someone speaks, words come out. The recording is kept as well until all of them are there, so nothing
/// is lost when the line breaks.
public protocol LiveLine: AnyObject, Sendable {
    /// Everything heard so far, each time there is more. What was heard is never taken back.
    @MainActor var onText: (@MainActor (String) -> Void)? { get set }
    func open()
    /// 16 bit, mono, `LiveSession.rate`.
    func add(_ sound: Data)
    /// Nothing more is said: everything that was. Not whole when the line didn't work, or didn't answer.
    func finish() async -> (text: String, isWhole: Bool)
    func close()
}

public final class OpenAILiveLine: LiveLine, @unchecked Sendable {
    @MainActor public var onText: (@MainActor (String) -> Void)?
    private let secrets: SecretStore
    private let url: URL
    private let names: [String]
    private let patience: TimeInterval
    private let queue = DispatchQueue(label: "micdrop.live", qos: .userInitiated)
    // Only on `queue`
    private var socket: URLSessionWebSocketTask?
    private var sound = Data() // not sent yet
    private var text = ""
    private var isBroken = false, isOver = false, endedEarly = false
    private var waiting: CheckedContinuation<(text: String, isWhole: Bool), Never>?
    private var givingUp: DispatchWorkItem?

    /// `names`: see `SpokenNames`. `patience`: seconds without a word, after the last sound, that are too long.
    public init(secrets: SecretStore, names: [String] = [], server: URL = URL(string: "https://api.openai.com/v1")!, patience: TimeInterval = 6) {
        self.secrets = secrets
        self.names = SpokenNames.clean(names)
        self.patience = patience
        url = LiveSession.url(server: server)
    }

    deinit { socket?.cancel(with: .goingAway, reason: nil) }

    public func open() {
        queue.async { [self] in
            guard socket == nil, !isOver else { return }
            guard let key = try? secrets.read(), !key.isEmpty else { return isBroken = true }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let socket = URLSession.openAI.webSocketTask(with: request)
            self.socket = socket
            socket.resume()
            send(LiveSession.settings(words: names))
            receive(from: socket)
        }
    }

    public func add(_ data: Data) {
        queue.async { [self] in
            guard !isOver, !isBroken else { return }
            sound.append(data)
            sendSound()
        }
    }

    public func finish() async -> (text: String, isWhole: Bool) {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                waiting = continuation
                guard socket != nil, !isBroken, !isOver else { return answer(isWhole: false) }
                sendSound(all: true)
                send(LiveSession.end)
                giveUpLater()
            }
        }
    }

    public func close() { queue.async { [self] in answer(isWhole: false) } }

    // MARK: On the queue

    private func sendSound(all: Bool = false) {
        guard socket != nil else { return }
        while sound.count >= (all ? 2 : LiveSession.piece) {
            send(LiveSession.sound(sound.prefix(LiveSession.piece)))
            sound = Data(sound.dropFirst(LiveSession.piece))
        }
    }

    private func send(_ event: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: event) else { return }
        socket?.send(.string(String(decoding: data, as: UTF8.self))) { [weak self] error in
            guard error != nil, let self else { return }
            queue.async { self.failed() }
        }
    }

    private func receive(from socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            guard let self else { return }
            queue.async { self.received(result, from: socket) }
        }
    }

    private func received(_ result: Result<URLSessionWebSocketTask.Message, any Error>, from socket: URLSessionWebSocketTask) {
        guard !isOver else { return }
        guard case .success(let message) = result else { return failed() }
        if case .string(let message) = message {
            switch LiveSession.event(in: message) {
            case .more(let more):
                text += more
                tell()
            case .whole(let all):
                // Before `finish()` it is only the end of a part, and the last one isn't all of it either
                guard waiting != nil else { endedEarly = true; break }
                // The final words count, also where they differ from those that came while it was said
                guard !endedEarly, !all.isEmpty || text.isEmpty else { return answer(isWhole: false) }
                text = all
                return answer(isWhole: true)
            case .problem: return failed()
            case .other: break
            }
            if waiting != nil { giveUpLater() }
        }
        receive(from: socket)
    }

    private func tell() {
        let text = text
        Task { @MainActor [weak self] in self?.onText?(text) }
    }

    private func failed() {
        guard !isOver else { return }
        isBroken = true
        sound = Data()
        if waiting != nil { answer(isWhole: false) }
    }

    private func giveUpLater() {
        givingUp?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.answer(isWhole: false) }
        givingUp = work
        queue.asyncAfter(deadline: .now() + patience, execute: work)
    }

    private func answer(isWhole: Bool) {
        isOver = true
        sound = Data()
        givingUp?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        waiting?.resume(returning: (text, isWhole))
        waiting = nil
    }
}
