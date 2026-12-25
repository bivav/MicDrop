import AVFoundation
import DictationCore

/// The words while they are being said, while the shortcut is held. `LiveTyping` types them. The whole recording is kept until
/// they are all there, so nothing is lost when the line breaks.
///
/// `prepare()` as soon as the key goes down, so the first word isn't missed and the line is open in time. No sound leaves
/// the Mac until `send()`, when it is clear that the key is held; a tap only calls `stop()`.
final class LiveWords: @unchecked Sendable {
    static let rate = 24_000.0
    private static let piece = 4_800 // bytes, a tenth of a second

    private let secrets: SecretStore
    private let url: URL
    private let ear: LiveEar
    private let queue = DispatchQueue(label: "micdrop.live", qos: .userInitiated)
    private var socket: URLSessionWebSocketTask?
    private var sound = Data()       // not sent yet
    private var text = ""
    private var held = false
    private var over = false
    private var broken = false
    private var done: CheckedContinuation<(text: String, isWhole: Bool), Never>?
    private var patience: DispatchWorkItem?
    private let words: [String]
    /// Everything heard so far, each time there is more, in the letters it was heard in.
    var onText: (@MainActor (String) -> Void)?
    /// For ./try-speech.sh: why it stopped.
    var onProblem: (@Sendable (String) -> Void)?

    init(secrets: SecretStore, words: [String] = [], server: URL = URL(string: "https://api.openai.com/v1")!, testAudio: URL? = nil) {
        self.secrets = secrets
        self.words = words
        ear = LiveEar(testAudio: testAudio)
        var parts = URLComponents(url: server.appendingPathComponent("realtime"), resolvingAgainstBaseURL: false)!
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        parts.queryItems = [URLQueryItem(name: "intent", value: "transcription")]
        url = parts.url!
    }

    deinit { ear.stop(); socket?.cancel(with: .goingAway, reason: nil) }

    func prepare() {
        ear.start { [weak self] data in
            self?.queue.async { [weak self] in
                guard let self, !self.over else { return }
                self.sound.append(data)
                self.sendSound()
            }
        }
        queue.async { [self] in
            guard socket == nil, !over, let key = try? secrets.read(), !key.isEmpty else { return }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let socket = URLSession.openAI.webSocketTask(with: request)
            self.socket = socket
            socket.resume()
            send(Self.settings(words: words))
            receive(from: socket)
        }
    }

    func send() { queue.async { [self] in held = true; sendSound() } }

    func stop() {
        ear.stop()
        queue.async { [self] in answer(false) }
    }

    /// The key was let go: everything that was said. Not whole when the line didn't work or didn't answer.
    func finish() async -> (text: String, isWhole: Bool) {
        try? await Task.sleep(for: .milliseconds(120)) // the end of the last word
        return await withCheckedContinuation { waiting in
            ear.stop { [self] in
                queue.async { [self] in
                    done = waiting
                    guard held, socket != nil, !broken, !over else { answer(false); return }
                    sendSound(all: true)
                    send(["type": "input_audio_buffer.commit"])
                    bePatient()
                }
            }
        }
    }

    /// Said in Hindi and Nepali too, but written in English. Without these the model writes them in Hindi letters.
    private static let english = """
        mic drop, meeting, cancel, message, call, video, reel, post, story, event, ticket, webinar, session, link, email, WhatsApp, Instagram, YouTube, \
        Zoom, app, website, online, payment, amount, invoice, account, bank, order, booking, office, team, client, plan, project, design, \
        poster, script, edit, upload, download, send, share, group, number, time, date, phone, laptop, computer, English, Hindi, Nepali, please, \
        sorry, thank you, okay, update, check, start, stop, change, problem, idea, free, late, ready, confirm, week, month, minute
        """.components(separatedBy: ", ")

    /// "low" because the fastest setting often gets the first word wrong. English is only a hint: it still hears other languages.
    static func settings(words: [String]) -> [String: Any] {
        let safe = words.filter { $0.rangeOfCharacter(from: CharacterSet(charactersIn: "<>").union(.newlines)) == nil }
        return ["type": "session.update", "session": ["type": "transcription", "audio": ["input": [
            "format": ["type": "audio/pcm", "rate": Int(rate)],
            "transcription": ["model": "gpt-live-transcribe", "prompt": TranscriptionHint.default, "keywords": english + safe, "languages": ["en"], "delay": "low"],
            "turn_detection": NSNull(),
        ]]]]
    }

    enum Event: Equatable { case more(String), whole(String), problem, other }

    static func event(in message: String) -> Event {
        guard let event = try? JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any] else { return .other }
        switch event["type"] as? String {
        case "conversation.item.input_audio_transcription.delta": return .more(event["delta"] as? String ?? "")
        case "conversation.item.input_audio_transcription.completed": return .whole(event["transcript"] as? String ?? "")
        case "conversation.item.input_audio_transcription.failed", "error": return .problem
        default: return .other
        }
    }

    // MARK: On the queue

    private func sendSound(all: Bool = false) {
        guard held, socket != nil else { return }
        while sound.count >= (all ? 2 : Self.piece) {
            send(["type": "input_audio_buffer.append", "audio": sound.prefix(Self.piece).base64EncodedString()])
            sound = Data(sound.dropFirst(Self.piece))
        }
    }

    private func send(_ event: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: event) else { return }
        socket?.send(.string(String(decoding: data, as: UTF8.self))) { [weak self] in if let error = $0 { self?.failed(error.localizedDescription) } }
    }

    private func receive(from socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard !self.over else { return }
                switch result {
                case .failure(let error): self.failed(error.localizedDescription)
                case .success(let message):
                    if case .string(let message) = message {
                        switch Self.event(in: message) {
                        case .more(let more):
                            self.text += more
                            let text = self.text
                            DispatchQueue.main.async { self.onText?(text) }
                        case .whole(let all):
                            if all.hasPrefix(self.text) { self.text = all } // or else what was shown stays
                            self.answer(true)
                            return
                        case .problem: self.failed(message)
                        case .other: break
                        }
                        if self.done != nil { self.bePatient() }
                    }
                    self.receive(from: socket)
                }
            }
        }
    }

    private func failed(_ why: String) {
        queue.async { [self] in
            guard !over else { return }
            broken = true
            onProblem?(why)
            if done != nil { answer(false) }
        }
    }

    /// Six seconds without a word after the key was let go is too long.
    private func bePatient() {
        patience?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.answer(false) }
        patience = work
        queue.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func answer(_ isWhole: Bool) {
        over = true
        sound = Data()
        patience?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        done?.resume(returning: (text, isWhole))
        done = nil
    }

    /// In English letters and without em dashes, like everything that is typed.
    static func shown(_ text: String) -> String {
        Dashes.removed(from: EnglishLetters.spellOut(text)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// The microphone as a stream of sound (24 kHz, 16 bit, mono), next to the recording. For a test, a file as fast as it was spoken.
final class LiveEar: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "micdrop.ear", qos: .userInitiated)
    private let testAudio: URL?
    private var session: AVCaptureSession?
    private var timer: DispatchSourceTimer?
    private var onSound: (@Sendable (Data) -> Void)?

    private static let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: LiveWords.rate, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
    ]

    init(testAudio: URL? = nil) { self.testAudio = testAudio }

    func start(_ onSound: @escaping @Sendable (Data) -> Void) {
        queue.async { [self] in
            self.onSound = onSound
            if let testAudio { play(testAudio); return }
            guard let device = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: device) else { return }
            let session = AVCaptureSession(), output = AVCaptureAudioDataOutput()
            output.audioSettings = Self.settings
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddInput(input), session.canAddOutput(output) else { return }
            session.addInput(input)
            session.addOutput(output)
            self.session = session
            session.startRunning()
        }
    }

    func stop(_ done: (@Sendable () -> Void)? = nil) {
        queue.async { [self] in
            onSound = nil
            done?()
            timer?.cancel(); timer = nil
            session?.stopRunning(); session = nil
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let block = CMSampleBufferGetDataBuffer(buffer), let data = try? block.dataBytes() else { return }
        onSound?(data)
    }

    private func play(_ file: URL) {
        guard var rest = Self.sound(of: file) else { return }
        let step = Int(LiveWords.rate / 10) * 2, timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            // Silence after the end, as from a microphone
            let next = rest.prefix(step)
            self?.onSound?(next + Data(count: step - next.count))
            rest = Data(rest.dropFirst(step))
        }
        timer.resume()
        self.timer = timer
    }

    static func sound(of file: URL) -> Data? {
        guard let input = try? AVAudioFile(forReading: file),
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: LiveWords.rate, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: input.processingFormat, to: format),
              let whole = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: AVAudioFrameCount(input.length)),
              (try? input.read(into: whole)) != nil,
              let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(input.length) * LiveWords.rate / input.processingFormat.sampleRate) + 4096)
        else { return nil }
        var given = false
        converter.convert(to: result, error: nil) { _, status in
            status.pointee = given ? .endOfStream : .haveData
            defer { given = true }
            return given ? nil : whole
        }
        guard let samples = result.int16ChannelData else { return nil }
        return Data(bytes: samples[0], count: Int(result.frameLength) * 2)
    }
}
