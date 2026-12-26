import AVFoundation

struct Clip: Sendable {
    let seconds: TimeInterval
    /// The loudest moment, in dB (0 is the loudest there is).
    let peak: Float
}

/// Records the Mac's current microphone. Works on its own queue: starting a Bluetooth mic can take a second, and keys must
/// not wait for it.
final class Recorder: NSObject, @unchecked Sendable {
    private let queue = DispatchQueue(label: "micdrop.recorder", qos: .userInitiated)
    private var recorder: AVAudioRecorder?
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

    func start(into file: URL, _ done: @escaping @MainActor (Bool) -> Void) {
        queue.async {
            self.peak = -160
            self.file = file
            if self.testAudio != nil { self.testStart = Date(); DispatchQueue.main.async { done(true) }; return }
            let recorder = try? AVAudioRecorder(url: file, settings: Self.settings)
            recorder?.isMeteringEnabled = true
            let ok = recorder?.record() ?? false
            if ok { self.recorder = recorder; self.startMeter() }
            DispatchQueue.main.async { done(ok) }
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
            guard let recorder = self.recorder else { DispatchQueue.main.async { done(nil) }; return }
            self.recorder = nil
            recorder.updateMeters()
            let clip = Clip(seconds: recorder.currentTime, peak: max(self.peak, recorder.peakPower(forChannel: 0)))
            recorder.stop()
            DispatchQueue.main.async { done(clip) }
        }
    }

    /// The app is closing: waits until the last words are in the file.
    func close() { queue.sync { recorder?.stop(); recorder = nil } }

    private func startMeter() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(40))
        timer.setEventHandler { [weak self] in
            guard let self, let recorder = self.recorder else { return }
            recorder.updateMeters()
            self.peak = max(self.peak, recorder.peakPower(forChannel: 0))
            let level = max(0, min(1, (recorder.averagePower(forChannel: 0) + 50) / 40)) // -50 dB quiet, -10 dB loud
            DispatchQueue.main.async { self.onLevel?(level) }
        }
        timer.resume()
        meter = timer
    }
}
