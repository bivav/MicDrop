import AppKit

/// The sound of the mic drop: soft and low, with a little knock so that small speakers play it too, and once more when it bounces.
@MainActor
enum Thud {
    private static var sound: NSSound?

    static func play(again: Double) {
        sound = NSSound(data: wave(again: again))
        sound?.play()
    }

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
