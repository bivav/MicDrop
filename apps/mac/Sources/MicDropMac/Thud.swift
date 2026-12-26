#if os(macOS)
import AppKit
#else
import AudioToolbox
#endif

/// The sound of the mic drop: soft and low, with a little knock so that small speakers play it too, and once more when it bounces.
@MainActor
enum Thud {
    #if os(macOS)
    private static var sound: NSSound?

    static func play(again: Double) {
        sound = NSSound(data: wave(again: again))
        sound?.play()
    }
    #else
    /// One of the phone's short sounds: silent when the phone is, and it never stops music or a recording.
    private(set) static var made: (again: Double, id: SystemSoundID)?

    /// Ahead of time, so that it is heard in the moment of the landing.
    static func prepare(again: Double) async {
        guard made?.again != again else { return }
        // A file of its own for each: iOS plays nothing for a second sound from the same file.
        let file = file(again)
        let id = await Task.detached(priority: .userInitiated) { () -> SystemSoundID? in
            var id: SystemSoundID = 0
            guard (try? wave(again: again).write(to: file, options: .atomic)) != nil,
                  AudioServicesCreateSystemSoundID(file as CFURL, &id) == kAudioServicesNoError else { return nil }
            return id
        }.value
        guard let id else { return }
        if let made, made.again != again {
            AudioServicesDisposeSystemSoundID(made.id)
            try? FileManager.default.removeItem(at: self.file(made.again))
        }
        made = (again, id)
    }

    private static func file(_ again: Double) -> URL { .temporaryDirectory.appending(path: "thud-\(Int(again * 100_000)).wav") }

    static func play() {
        if let made { AudioServicesPlaySystemSound(made.id) }
    }
    #endif

    nonisolated static func wave(again: Double) -> Data {
        let rate = 44_100, count = Int((again + 0.3) * Double(rate))
        func knock(_ t: Double) -> Double {
            guard t >= 0 else { return 0 }
            let deep = sin(2 * .pi * (72 * t + 95 * (1 - exp(-t * 34)) / 34)) * exp(-t * 17)
            return 0.62 * deep + 0.30 * sin(2 * .pi * 236 * t) * exp(-t * 34) + 0.10 * sin(2 * .pi * 900 * t) * exp(-t * 160)
        }
        var data = Data()
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(Data("RIFF".utf8)); add(UInt32(36 + count * 2)); data.append(Data("WAVEfmt ".utf8))
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16))
        data.append(Data("data".utf8)); add(UInt32(count * 2))
        for i in 0..<count {
            let t = Double(i) / Double(rate), end = min(1, Double(count - i) / 400)
            add(Int16(max(-1, min(1, 0.55 * end * (knock(t) + 0.3 * knock(t - again)))) * 32_000))
        }
        return data
    }
}
