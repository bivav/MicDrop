import AVFoundation

struct Clip: Sendable {
    let seconds: TimeInterval
    /// The loudest moment, in dB (0 is the loudest there is).
    let peak: Float
}

/// Records into one file: Apple's recorder, or a pretend one in tests.
protocol Microphone: AnyObject, Sendable {
    var isRecording: Bool { get }
    /// 0 once it has stopped, whoever stopped it.
    var currentTime: TimeInterval { get }
    /// In dB, as they were at `updateMeters`.
    var level: Float { get }
    var peak: Float { get }
    func updateMeters()
    func record() -> Bool
    func stop()
    /// Called on any thread when it has stopped, also when that wasn't asked for.
    func onEnd(_ tell: @escaping @Sendable () -> Void)
}

private final class AppleMicrophone: NSObject, Microphone, AVAudioRecorderDelegate, @unchecked Sendable {
    private let recorder: AVAudioRecorder
    private var tell: (@Sendable () -> Void)?

    init?(file: URL) {
        guard let recorder = try? AVAudioRecorder(url: file, settings: Recorder.settings) else { return nil }
        self.recorder = recorder
        super.init()
        recorder.isMeteringEnabled = true
        recorder.delegate = self
    }

    var isRecording: Bool { recorder.isRecording }
    var currentTime: TimeInterval { recorder.currentTime }
    var level: Float { recorder.averagePower(forChannel: 0) }
    var peak: Float { recorder.peakPower(forChannel: 0) }
    func updateMeters() { recorder.updateMeters() }
    func record() -> Bool { recorder.record() }
    func stop() { recorder.stop() }
    func onEnd(_ tell: @escaping @Sendable () -> Void) { self.tell = tell }

    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) { tell?() }
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) { tell?() }
}

/// Records the Mac's current microphone. Works on its own queue: starting a Bluetooth mic can take a second, and keys must
/// not wait for it.
final class Recorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "micdrop.recorder", qos: .userInitiated)
    private let open: (URL) -> (any Microphone)?
    private var microphone: (any Microphone)?
    /// How long it has recorded. Kept, as a microphone that went away says 0.
    private var seconds: TimeInterval = 0
    private var meter: DispatchSourceTimer?
    private var peak: Float = -160
    /// Set for tests: this file is "heard" instead of the microphone.
    var testAudio: URL?
    private var testStart: Date?
    var onLevel: (@MainActor (Float) -> Void)?

    /// Bare AAC (ADTS), written about once a second: what is in the file can be read at any time. An m4a can't be before it
    /// is closed, so a crash would lose all of it. `M4A` makes one of it for OpenAI.
    static let mimeType = "audio/aac"
    static var settings: [String: Any] {
        [AVAudioFileTypeKey: Int(kAudioFileAAC_ADTSType), AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
         AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000]
    }
    private var file: URL?

    init(open: @escaping (URL) -> (any Microphone)? = { AppleMicrophone(file: $0) }) { self.open = open }

    /// `ended`: the microphone went away meanwhile. What was recorded until then waits for `stop`.
    func start(into file: URL, ended: @escaping @MainActor @Sendable () -> Void = {}, _ done: @escaping @MainActor (Bool) -> Void) {
        queue.async {
            self.peak = -160
            self.seconds = 0
            self.file = file
            if self.testAudio != nil { self.testStart = Date(); DispatchQueue.main.async { done(true) }; return }
            let microphone = self.open(file), ok = microphone?.record() ?? false
            if ok, let microphone {
                self.microphone = microphone
                self.startMeter(ended)
                self.watch(microphone, ended)
            }
            DispatchQueue.main.async { done(ok) }
        }
    }

    /// Goes on in another file, and gives what was recorded so far. The new file listens before the old one stops, so nothing
    /// is lost between them. False: it couldn't go on.
    func turn(into next: URL, ended: @escaping @MainActor @Sendable () -> Void = {}, _ done: @escaping @MainActor (Clip?, Bool) -> Void) {
        queue.async {
            guard let old = self.microphone else { DispatchQueue.main.async { done(nil, false) }; return }
            let new = self.open(next), ok = new?.record() ?? false
            self.listen(to: old)
            let clip = Clip(seconds: self.seconds, peak: self.peak)
            self.microphone = ok ? new : nil
            self.meter?.cancel(); self.meter = nil
            old.stop()
            self.peak = -160
            self.seconds = 0
            self.file = next
            if ok, let new { self.startMeter(ended); self.watch(new, ended) }
            DispatchQueue.main.async { done(clip, ok) }
        }
    }

    func stop(_ done: @escaping @MainActor (Clip?) -> Void) {
        queue.async {
            self.meter?.cancel(); self.meter = nil
            if let testAudio = self.testAudio, let file = self.file {
                try? (try? Data(contentsOf: testAudio))?.write(to: file)
                let clip = Clip(seconds: Date().timeIntervalSince(self.testStart ?? Date()), peak: -10)
                DispatchQueue.main.async { done(clip) }
                return
            }
            guard let microphone = self.microphone else { DispatchQueue.main.async { done(nil) }; return }
            self.listen(to: microphone)
            self.microphone = nil
            microphone.stop()
            let clip = Clip(seconds: self.seconds, peak: self.peak)
            DispatchQueue.main.async { done(clip) }
        }
    }

    /// The app is closing: waits until the last words are in the file.
    func close() { queue.sync { microphone?.stop(); microphone = nil } }

    /// How long and how loud it is by now.
    private func listen(to microphone: any Microphone) {
        guard microphone.isRecording else { return }
        microphone.updateMeters()
        seconds = max(seconds, microphone.currentTime)
        peak = max(peak, microphone.peak)
    }

    private func watch(_ microphone: any Microphone, _ ended: @escaping @MainActor @Sendable () -> Void) {
        microphone.onEnd { [weak self, weak microphone] in
            self?.queue.async { [weak self] in
                guard let self, let microphone, self.microphone === microphone else { return } // or it was asked to stop
                self.wentAway(ended)
            }
        }
    }

    /// Once: the meter stops, and with it both ways to notice.
    private func wentAway(_ ended: @escaping @MainActor @Sendable () -> Void) {
        guard let meter else { return }
        meter.cancel(); self.meter = nil
        DispatchQueue.main.async { ended() }
    }

    private func startMeter(_ ended: @escaping @MainActor @Sendable () -> Void) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(40))
        timer.setEventHandler { [weak self] in
            guard let self, let microphone = self.microphone else { return }
            guard microphone.isRecording || self.seconds == 0 else { return self.wentAway(ended) } // not every one says so
            self.listen(to: microphone)
            let level = max(0, min(1, (microphone.level + 50) / 40)) // -50 dB quiet, -10 dB loud
            DispatchQueue.main.async { self.onLevel?(level) }
        }
        timer.resume()
        meter = timer
    }
}
