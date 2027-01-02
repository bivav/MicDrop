import DictationCore
import SwiftUI
import UIKit

/// How strongly somebody speaks: how far they stand out from the room, up to the loudest they were. A fixed limit would take
/// a soft voice for silence, and nobody knows how loud a voice arrives. In decibels, ten levels a second.
struct VoiceMeter {
    /// `silence`: below that nothing is a voice. `above`: the noise of a room goes up and down by less. `least`: from there to a
    /// strong voice, so that a whisper isn't one.
    private static let silence: Float = -66, above: Float = 6, least: Float = 12
    /// The quietest is between two words. Both come back slowly, for when the room or the voice changes.
    private static let rise: Float = 0.15, fall: Float = 0.2
    private var room: Float?, loudest: Float = -.infinity

    /// 0...1 for the next level of the recorder. 0 is what it says before the microphone gave anything.
    mutating func strength(of rms: Float) -> Float {
        guard rms > 0 else { return 0 }
        let level = max(Self.silence, 20 * log10(rms))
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

    var isListening: Bool { if case .recording = mic { true } else { ownListening != .off } }

    /// The mic is wide then. While it only waits for somebody to talk, Mochi in it is enough.
    var showsWave: Bool { if case .recording = mic { true } else { ownListening == .talking } }
}

/// The Mac's wave, in pink: three see-through ribbons that twist around a bright thread. Each sound begins in the middle.
/// `MochiStage` moves it on and draws it again. Not a `TimelineView`: on a real iPhone, though not in the simulator, that
/// never drew it again while it listened, so the wave lay flat or never came.
final class SilkWaveView: UIView {
    /// The size of the Mac's wave.
    static let size = CGSize(width: Design.Size.micWave, height: Design.Size.micWaveHeight)
    private let motion: WaveMotion
    private let isStill: () -> Bool

    /// Waves, speed, start and size of a ribbon, how far its other edge is turned, and its colours from left to right.
    private struct Ribbon { let waves, speed, start, size, twist: Double; let tones: [Int] }
    private static let ribbons = [Ribbon(waves: 1.15, speed: 0.72, start: 0.4, size: 0.92, twist: 1.5, tones: [0, 1, 0]),
                                  Ribbon(waves: 1.55, speed: -0.9, start: 2.3, size: 0.78, twist: 1.2, tones: [1, 0, 2]),
                                  Ribbon(waves: 1.3, speed: 1.1, start: 4.1, size: 0.86, twist: 0.9, tones: [2, 1, 2])]
    private static let thread = Ribbon(waves: 1.4, speed: 1, start: 0, size: 0.6, twist: 0, tones: [])

    init(motion: WaveMotion, isStill: @escaping () -> Bool) {
        self.motion = motion
        self.isStill = isStill
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        alpha = 0
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (wave: SilkWaveView, _) in wave.setNeedsDisplay() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func come() {
        setNeedsDisplay()
        UIView.animate(withDuration: 0.25, delay: 0.1, options: [.curveEaseOut, .beginFromCurrentState]) { self.alpha = 1 }
    }

    func go() {
        guard alpha > 0 else { return }
        UIView.animate(withDuration: 0.3, delay: isStill() ? 0 : 0.1, options: [.curveEaseOut, .beginFromCurrentState]) { self.alpha = 0 }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let size = bounds.size, isStill = isStill(), isDay = traitCollection.userInterfaceStyle != .dark
        let tones = [Design.Color.silkDeep, Design.Color.silkMiddle, Design.Color.silkSoft].map { $0.uiColor.resolvedColor(with: traitCollection) }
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
        /// Fills `path`, or a line along it, with colours from left to right.
        func paint(_ path: CGPath, _ colors: [UIColor], line: CGFloat? = nil) {
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
            context.saveGState()
            context.addPath(line.map { path.copy(strokingWithWidth: $0, lineCap: .round, lineJoin: .round, miterLimit: 10) } ?? path)
            context.clip()
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: 0), options: [])
            context.restoreGState()
        }
        func path(_ points: [CGPoint], closed: Bool = false) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            if closed { path.closeSubpath() }
            return path
        }
        context.setBlendMode(isDay ? .multiply : .plusLighter)
        for r in Self.ribbons {
            let edge = (0...steps).map { point($0, r) }, other = (0...steps).reversed().map { point($0, r, turned: r.twist, by: 0.45) }
            let own = r.tones.map { tones[$0] }
            paint(path(edge + other, closed: true), own.map { $0.withAlphaComponent(isDay ? 0.30 : 0.42) })
            paint(path(edge), [own[0].withAlphaComponent(0)] + own.map { $0.withAlphaComponent(0.75) } + [own[2].withAlphaComponent(0)], line: 0.8)
        }
        context.setBlendMode(.normal)
        let line = path((0...steps).map { point($0, Self.thread) }), bright = Design.Color.silkThread.uiColor.resolvedColor(with: traitCollection)
        let ends = isDay ? bright : tones[2]
        context.saveGState()
        context.setShadow(offset: .zero, blur: 8, color: tones[1].withAlphaComponent(0.9).cgColor)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        paint(line, [tones[2].withAlphaComponent(0), tones[2].withAlphaComponent(isDay ? 0.35 : 0.5), tones[2].withAlphaComponent(0)], line: 2.7)
        context.endTransparencyLayer()
        context.restoreGState()
        paint(line, [ends.withAlphaComponent(0), ends.withAlphaComponent(0.7), bright, ends.withAlphaComponent(0.7), ends.withAlphaComponent(0)], line: 1.5)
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
