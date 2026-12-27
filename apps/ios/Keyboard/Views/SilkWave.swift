import DictationCore
import SwiftUI

/// How strongly somebody speaks: how far they stand out from the room, up to the loudest they were. A fixed limit would take
/// a soft voice for silence, and nobody knows how loud a voice arrives. In decibels, ten levels a second.
struct VoiceMeter {
    /// `silence`: below that nothing is a voice. `above`: the noise of a room goes up and down by less. `least`: from there to a
    /// strong voice, so that a whisper isn't one.
    private static let silence: Float = -66, above: Float = 6, least: Float = 12
    /// The quietest is between two words. Both come back slowly, for when the room or the voice changes.
    private static let rise: Float = 0.15, fall: Float = 0.2
    private var room: Float?, loudest: Float = -.infinity

    /// 0...1 for the next level of the recorder.
    mutating func strength(of rms: Float) -> Float {
        let level = max(Self.silence, 20 * log10(max(rms, .leastNormalMagnitude)))
        let room = min(level, (room ?? level) + Self.rise), start = room + Self.above
        self.room = room
        loudest = max(level, loudest - Self.fall)
        return min(1, max(0, (level - start) / max(Self.least, loudest - start)))
    }
}

extension KeyboardModel {
    /// 0...1, from the last moments.
    var voice: CGFloat {
        guard isListening else { return 0 }
        let recent = levels.suffix(2)
        return CGFloat(recent.reduce(0, +) / Float(max(1, recent.count)))
    }

    var isListening: Bool { if case .recording = mic { true } else { false } }
}

/// The Mac's wave, in pink: three see-through ribbons that twist around a bright thread. Each sound begins in the middle.
struct SilkWave: View {
    let motion: WaveMotion
    let isStill: Bool
    @Environment(\.colorScheme) private var scheme

    /// Waves, speed, start and size of a ribbon, how far its other edge is turned, and its colours from left to right.
    private struct Ribbon { let waves, speed, start, size, twist: Double; let tones: [Int] }
    private static let ribbons = [Ribbon(waves: 1.15, speed: 0.72, start: 0.4, size: 0.92, twist: 1.5, tones: [0, 1, 0]),
                                  Ribbon(waves: 1.55, speed: -0.9, start: 2.3, size: 0.78, twist: 1.2, tones: [1, 0, 2]),
                                  Ribbon(waves: 1.3, speed: 1.1, start: 4.1, size: 0.86, twist: 0.9, tones: [2, 1, 2])]
    private static let thread = Ribbon(waves: 1.4, speed: 1, start: 0, size: 0.6, twist: 0, tones: [])

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: isStill)) { _ in
            Canvas { context, size in draw(in: &context, size) }
        }
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, _ size: CGSize) {
        let isDay = scheme == .light, tones = [Design.Color.silkDeep.color, Design.Color.silkMiddle.color, Design.Color.silkSoft.color]
        let steps = max(24, Int(size.width / 1.5)), room = Double(size.height) / 2 - 1, phase = isStill ? 0.9 : motion.phase * 1.3
        let heights = (0...steps).map { i -> Double in
            let side = abs(Double(i) / Double(steps) - 0.5) * 2, loud = isStill ? 0.55 : motion.level(ago: side * side * 0.3)
            return room * pow(1 - side * side, 1.7) * (0.07 + 0.93 * loud)
        }
        func point(_ i: Int, _ r: Ribbon, turned: Double = 0, by part: Double = 1) -> CGPoint {
            let along = Double(i) / Double(steps)
            return CGPoint(x: Double(size.width) * along, y: Double(size.height) / 2
                + heights[i] * r.size * part * sin((along - 0.5) * 2 * .pi * r.waves + phase * r.speed + r.start + turned))
        }
        func across(_ colors: [Color]) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
        }
        var silk = context
        silk.blendMode = isDay ? .multiply : .plusLighter
        for r in Self.ribbons {
            let edge = (0...steps).map { point($0, r) }, other = (0...steps).reversed().map { point($0, r, turned: r.twist, by: 0.45) }
            silk.fill(Path { $0.addLines(edge + other); $0.closeSubpath() }, with: across(r.tones.map { tones[$0].opacity(isDay ? 0.30 : 0.42) }))
            silk.stroke(Path { $0.addLines(edge) }, with: across([tones[r.tones[0]].opacity(0)] + r.tones.map { tones[$0].opacity(0.75) } + [tones[r.tones[2]].opacity(0)]), lineWidth: 0.8)
        }
        let line = Path { $0.addLines((0...steps).map { point($0, Self.thread) }) }, bright = Design.Color.silkThread.color, ends = isDay ? bright : tones[2]
        context.drawLayer { glow in
            glow.addFilter(.shadow(color: tones[1].opacity(0.9), radius: 4))
            glow.stroke(line, with: across([tones[2].opacity(0), tones[2].opacity(isDay ? 0.35 : 0.5), tones[2].opacity(0)]), lineWidth: 2.7)
        }
        context.stroke(line, with: across([ends.opacity(0), ends.opacity(0.7), bright, ends.opacity(0.7), ends.opacity(0)]), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }
}

/// Three dots that take turns: the words are being written.
struct WritingDots: View {
    let isStill: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill)) { time in
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    let up = isStill ? 0.5 : pow(max(0, sin(time.date.timeIntervalSinceReferenceDate.remainder(dividingBy: 1.05) / 1.05 * 2 * .pi - Double(i) * 0.9)), 1.5)
                    Circle().frame(width: 5, height: 5).opacity(0.4 + 0.6 * up).offset(y: -2.5 * up)
                }
            }
            .foregroundStyle(Design.Color.silkDeep.color)
        }
    }
}
