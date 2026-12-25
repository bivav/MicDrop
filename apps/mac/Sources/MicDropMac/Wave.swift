import Foundation

/// Turns the 25 levels a second of the microphone into one flowing movement: up quickly, down gently, never a jump.
final class WaveMotion {
    /// How far back it remembers, in seconds.
    static let memory = 0.9
    private(set) var phase = 0.0
    private var near = 0.0, now = 0.0, last: Double?
    private var past: [(time: Double, level: Double)] = []

    func step(to level: CGFloat, at time: Double) {
        let dt = min(0.05, max(0, time - (last ?? time)))
        last = time
        let target = Double(level)
        near += (target - near) * (1 - exp(-dt * (target > near ? 22 : 7)))
        now += (near - now) * (1 - exp(-dt * 20)) // the second time rounds off the corners
        phase += dt * (0.9 + 4.6 * now)
        past.append((time, now))
        if let first = past.firstIndex(where: { $0.time > time - Self.memory - 0.1 }), first > 0 { past.removeFirst(first) }
    }

    func level(ago: Double) -> Double {
        guard let last, let after = past.firstIndex(where: { $0.time >= last - ago }) else { return now }
        guard after > 0 else { return past[0].level }
        let a = past[after - 1], b = past[after], part = (last - ago - a.time) / max(b.time - a.time, 1e-6)
        return a.level + (b.level - a.level) * part
    }
}
