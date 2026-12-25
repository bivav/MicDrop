import AVFoundation

struct Clip: Sendable {
    let url: URL
    let seconds: TimeInterval
    /// The loudest moment, in dB (0 is the loudest there is).
    let peak: Float
}

/// Records the Mac's current microphone into a small m4a. Works on its own queue: starting a Bluetooth mic can take a
/// second, and keys must not wait for it.
final class Recorder: NSObject, @unchecked Sendable {
    private let queue = DispatchQueue(label: "micdrop.recorder", qos: .userInitiated)
    private var recorder: AVAudioRecorder?
    private var meter: DispatchSourceTimer?
    private var peak: Float = -160
    /// Set for tests: this file is "heard" instead of the microphone.
    var testAudio: URL?
    private var testStart: Date?
    var onLevel: (@MainActor (Float) -> Void)?

    static func newFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-\(UUID().uuidString).m4a")
    }

    func start(_ done: @escaping @MainActor (Bool) -> Void) {
        queue.async {
            self.peak = -160
            if self.testAudio != nil { self.testStart = Date(); DispatchQueue.main.async { done(true) }; return }
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
                                           AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000]
            let recorder = try? AVAudioRecorder(url: Self.newFile(), settings: settings)
            recorder?.isMeteringEnabled = true
            let ok = recorder?.record() ?? false
            if ok { self.recorder = recorder; self.startMeter() } else { recorder?.deleteRecording() }
            DispatchQueue.main.async { done(ok) }
        }
    }

    func stop(_ done: @escaping @MainActor (Clip?) -> Void) {
        queue.async {
            self.meter?.cancel(); self.meter = nil
            if let file = self.testAudio {
                let copy = Self.newFile()
                try? FileManager.default.copyItem(at: file, to: copy)
                let clip = Clip(url: copy, seconds: Date().timeIntervalSince(self.testStart ?? Date()), peak: -10)
                DispatchQueue.main.async { done(clip) }
                return
            }
            guard let recorder = self.recorder else { DispatchQueue.main.async { done(nil) }; return }
            self.recorder = nil
            recorder.updateMeters()
            let clip = Clip(url: recorder.url, seconds: recorder.currentTime, peak: max(self.peak, recorder.peakPower(forChannel: 0)))
            recorder.stop()
            DispatchQueue.main.async { done(clip) }
        }
    }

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
