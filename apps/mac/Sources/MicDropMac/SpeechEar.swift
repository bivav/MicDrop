import AVFoundation
import SoundAnalysis

/// What the microphone hears, ten times a second. `speech` and `whistle`: how sure it is, from 0 to 1, for the last half second.
/// `level`: how loud the newest tenth of a second is, in dB; 0 is the loudest there is.
struct Heard: Sendable {
    var speech = 0.0, whistle = 0.0
    var level: Float = -160
    var at: TimeInterval = 0
}

/// Two may listen at the same time, with one microphone: who waits for words, and who waits for a whistle.
@MainActor
protocol Listening: AnyObject {
    func listen(for what: Sought, _ hear: @escaping (Heard) -> Void)
    func stop(_ what: Sought)
    /// The sound itself, from a moment ago on. Nil: nobody wants it any more.
    func pass(to sink: (@Sendable (Data) -> Void)?)
}

/// Keeps the last moment of sound, as a voice is only recognised once a word has begun. Whoever writes along gets it from there on.
final class SoundTap: @unchecked Sendable {
    /// Less than a pause, so that no word is heard twice.
    static let before: TimeInterval = 0.9
    private let most = Int(before * LiveWords.rate) * 2
    private let lock = NSLock()
    private var recent = Data()
    private var sink: (@Sendable (Data) -> Void)?

    func add(_ sound: Data) {
        lock.withLock {
            if let sink { sink(sound); return }
            recent.append(sound)
            if recent.count > most { recent = Data(recent.suffix(most)) }
        }
    }

    func pass(to sink: (@Sendable (Data) -> Void)?) {
        lock.withLock {
            if let sink, !recent.isEmpty { sink(recent) }
            recent = Data()
            self.sink = sink
        }
    }
}

enum Sought { case words, whistle }

/// Sound as it comes, 24 kHz, 16 bit, mono: the microphone, or a pretend one in tests.
protocol SoundSource: AnyObject, Sendable {
    func start(_ onSound: @escaping @Sendable (Data) -> Void)
    func stop(_ done: (@Sendable () -> Void)?)
}
extension LiveEar: SoundSource {}

/// Tells speech and whistling from every other sound, with the classifier that is part of macOS. How loud something is doesn't
/// tell: a voice in a room with an echo is as steady as a fan. Nothing leaves this Mac for that, and no sound is kept but
/// the last moment (`SoundTap`).
@MainActor
final class SpeechEar: Listening {
    /// The microphone gives nothing for this long, for example because another one was plugged in: it is opened again.
    private let silence: TimeInterval
    private let source: any SoundSource
    private var hearers: [Sought: (Heard) -> Void] = [:]
    private var round = 0
    private var last: TimeInterval = 0
    private var check: Timer?
    private let tap = SoundTap()
    private nonisolated static let queue = DispatchQueue(label: "micdrop.speech", qos: .userInitiated)

    nonisolated init(source: any SoundSource = LiveEar(), silence: TimeInterval = 4) { self.source = source; self.silence = silence }

    func listen(for what: Sought, _ hear: @escaping (Heard) -> Void) {
        let isOn = !hearers.isEmpty
        hearers[what] = hear
        guard !isOn else { return }
        open()
        check = Timer.scheduledTimer(withTimeInterval: silence / 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, ProcessInfo.processInfo.systemUptime - self.last > self.silence else { return }
                self.source.stop(nil)
                self.open()
            }
        }
    }

    private func open() {
        round += 1
        last = ProcessInfo.processInfo.systemUptime
        let mine = round, queue = Self.queue, tap = tap
        let ears = Classifier { heard in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.round == mine else { return }
                    self.last = ProcessInfo.processInfo.systemUptime
                    for hear in Array(self.hearers.values) { hear(heard) }
                }
            }
        }
        source.start { sound in tap.add(sound); queue.async { ears.hear(sound) } }
    }

    func stop(_ what: Sought) {
        guard hearers.removeValue(forKey: what) != nil, hearers.isEmpty else { return }
        round += 1
        check?.invalidate(); check = nil
        source.stop(nil)
        tap.pass(to: nil)
    }

    func pass(to sink: (@Sendable (Data) -> Void)?) { tap.pass(to: sink) }

    /// The first time takes a moment, and the first word shouldn't wait for it.
    nonisolated static func wake() { queue.async { Classifier { _ in }.hear(Data(count: 2 * Int(LiveWords.rate))) } }
}

/// Used on one queue only.
private final class Classifier: NSObject, SNResultsObserving, @unchecked Sendable {
    static let window = 0.5, step = 0.1
    private let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: LiveWords.rate, channels: 1, interleaved: true)!
    private let analyzer: SNAudioStreamAnalyzer
    private let tell: @Sendable (Heard) -> Void
    private let lock = NSLock()
    private var place: AVAudioFramePosition = 0
    private var began: TimeInterval?
    /// How loud every piece was, without the rumble below a voice.
    private var pieces: [(end: Double, power: Double, count: Int)] = []
    private var before = (sound: 0.0, clean: 0.0)

    init(_ tell: @escaping @Sendable (Heard) -> Void) {
        self.tell = tell
        analyzer = SNAudioStreamAnalyzer(format: format)
        super.init()
        guard let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) else { return }
        request.windowDuration = CMTime(seconds: Self.window, preferredTimescale: 48_000)
        request.overlapFactor = 1 - Self.step / Self.window
        try? analyzer.add(request, withObserver: self)
    }

    func hear(_ data: Data) {
        let count = data.count / 2
        guard count > 0, let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let samples = sound.int16ChannelData?[0] else { return }
        sound.frameLength = AVAudioFrameCount(count)
        data.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples, count: count * 2))
        var power = 0.0
        for at in 0..<count {
            let now = Double(samples[at]) / 32768
            before.clean = 0.95 * (before.clean + now - before.sound) // from about 200 Hz up
            before.sound = now
            power += before.clean * before.clean
        }
        lock.withLock {
            if began == nil { began = ProcessInfo.processInfo.systemUptime - Double(count) / LiveWords.rate }
            pieces.append((Double(place + AVAudioFramePosition(count)) / LiveWords.rate, power, count))
            if pieces.count > 400 { pieces.removeFirst(200) }
        }
        analyzer.analyze(sound, atAudioFramePosition: place)
        place += AVAudioFramePosition(count)
    }

    func request(_ request: any SNRequest, didProduce result: any SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        let end = result.timeRange.end.seconds
        func sure(_ sound: String) -> Double { result.classification(forIdentifier: sound)?.confidence ?? 0 }
        let (level, began) = lock.withLock {
            let newest = pieces.filter { $0.end > end - Self.step && $0.end <= end + 0.001 }, count = newest.reduce(0) { $0 + $1.count }
            return (count == 0 ? -160 : Float(10 * log10(max(1e-16, newest.reduce(0) { $0 + $1.power } / Double(count)))), self.began ?? 0)
        }
        tell(Heard(speech: sure("speech"), whistle: sure("whistling"), level: level, at: began + end))
    }
}
