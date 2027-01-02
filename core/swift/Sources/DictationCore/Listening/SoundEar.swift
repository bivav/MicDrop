import AVFoundation
import SoundAnalysis

/// What was heard, ten times a second. `speech` and `whistle`: how sure it is, from 0 to 1, for the last half second.
/// `level`: how loud the newest tenth of a second is, in dB; 0 is the loudest there is.
public struct Heard: Sendable, Equatable {
    public var speech = 0.0, whistle = 0.0
    public var level: Float = -160
    /// In seconds of sound since the first.
    public var at: TimeInterval = 0

    public init(speech: Double = 0, whistle: Double = 0, level: Float = -160, at: TimeInterval = 0) {
        (self.speech, self.whistle, self.level, self.at) = (speech, whistle, level, at)
    }
}

/// Tells speech and whistling from every other sound, with the classifier that is part of iOS and macOS. How loud something is doesn't
/// tell: a voice in a room with an echo is as steady as a fan. Nothing leaves the phone, and no sound is kept.
public final class SoundEar: Sendable {
    /// One for all, so that an old one is never at work beside a new one.
    private static let queue = DispatchQueue(label: "micdrop.ear", qos: .userInitiated)
    private let classifier: Classifier

    /// `tell` comes on a queue of its own.
    public init(_ tell: @escaping @Sendable (Heard) -> Void) { classifier = Classifier(tell) }

    /// Sound as it comes: `LiveSession.rate`, 16 bit, mono.
    public func hear(_ sound: Data) {
        Self.queue.async { [classifier] in classifier.hear(sound) }
    }
}

/// Used on one queue only.
private final class Classifier: NSObject, SNResultsObserving, @unchecked Sendable {
    private static let window = 0.5, step = 0.1, rate = Double(LiveSession.rate)
    private let tell: @Sendable (Heard) -> Void
    private let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true)
    /// Made with the first sound: that takes a moment, and the keys must not wait for it.
    private var analyzer: SNAudioStreamAnalyzer?
    private let lock = NSLock()
    private var place: AVAudioFramePosition = 0
    /// How loud every piece was, without the rumble below a voice.
    private var pieces: [(end: Double, power: Double, count: Int)] = []
    private var before = (sound: 0.0, clean: 0.0)

    init(_ tell: @escaping @Sendable (Heard) -> Void) { self.tell = tell }

    private func wake() -> SNAudioStreamAnalyzer? {
        if let analyzer { return analyzer }
        guard let format, let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) else { return nil }
        request.windowDuration = CMTime(seconds: Self.window, preferredTimescale: 48_000)
        request.overlapFactor = 1 - Self.step / Self.window
        let new = SNAudioStreamAnalyzer(format: format)
        try? new.add(request, withObserver: self)
        analyzer = new
        return new
    }

    func hear(_ data: Data) {
        let count = data.count / 2
        guard count > 0, let analyzer = wake(), let format, let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let samples = sound.int16ChannelData?[0] else { return }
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
            pieces.append((Double(place + AVAudioFramePosition(count)) / Self.rate, power, count))
            if pieces.count > 400 { pieces.removeFirst(200) }
        }
        analyzer.analyze(sound, atAudioFramePosition: place)
        place += AVAudioFramePosition(count)
    }

    func request(_ request: any SNRequest, didProduce result: any SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        let end = result.timeRange.end.seconds
        func sure(_ sound: String) -> Double { result.classification(forIdentifier: sound)?.confidence ?? 0 }
        let level = lock.withLock {
            let newest = pieces.filter { $0.end > end - Self.step && $0.end <= end + 0.001 }, count = newest.reduce(0) { $0 + $1.count }
            return count == 0 ? -160 : Float(10 * log10(max(1e-16, newest.reduce(0) { $0 + $1.power } / Double(count))))
        }
        tell(Heard(speech: sure("speech"), whistle: sure("whistling"), level: level, at: end))
    }
}
