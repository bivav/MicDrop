import DictationCore
import UIKit

/// The mic drop: a small hop out of its button, down onto the lowest row of keys, and bounces that lose their strength.
/// In points and seconds.
struct MochiDrop {
    struct Hit { let time: Double, place: CGPoint, power: Double }

    private static let pull = 2500.0, hop = 150.0, springy = 0.4 // not in shared/design: how it falls, as in Android's Moves.kt
    /// How it leans at first, and when it lies there.
    static let upright = 0.42, lying = -0.783 // not in shared/design: how it falls, as in Android's Moves.kt
    let from: CGPoint, floor: CGPoint
    private(set) var hits: [Hit] = []
    /// It lies still.
    private(set) var end = 0.0
    /// From the first landing to the second.
    var again: Double { hits.count > 1 ? hits[1].time - hits[0].time : 0 }

    init(from: CGPoint, floor: CGPoint) {
        self.from = from
        self.floor = floor
        let deep = max(0, Double(floor.y - from.y))
        var speed = (Self.hop * Self.hop + 2 * Self.pull * deep).squareRoot(), times: [Double] = [(Self.hop + speed) / Self.pull]
        while speed * Self.springy > 60 {
            speed *= Self.springy
            times.append(times[times.count - 1] + 2 * speed / Self.pull)
        }
        end = times[times.count - 1]
        hits = times.enumerated().map { Hit(time: $1, place: CGPoint(x: across($1), y: floor.y), power: pow(Self.springy, Double($0))) }
    }

    private func across(_ t: Double) -> CGFloat {
        from.x + (floor.x - from.x) * CGFloat(1 - pow(1 - min(1, t / end), 1.25))
    }

    func at(_ t: Double) -> (place: CGPoint, lean: Double, squash: Double) {
        let squash = hits.reduce(1) { $0 - 0.24 * $1.power * exp(-pow((t - $1.time - 0.012) / 0.04, 2)) }, first = hits[0].time
        if t < first {
            let part = t / first
            return (CGPoint(x: across(t), y: Double(from.y) - Self.hop * t + Self.pull / 2 * t * t), Self.upright + (Self.lying - Self.upright) * part * part, squash)
        }
        guard let i = hits.lastIndex(where: { $0.time <= t }), i + 1 < hits.count else { return (floor, Self.lying, squash) }
        let since = t - hits[i].time, long = hits[i + 1].time - hits[i].time
        return (CGPoint(x: across(t), y: Double(floor.y) - Self.pull / 2 * since * (long - since)), Self.lying - 0.9 * long * sin(.pi * since / long), squash)
    }
}

/// In front of the whole keyboard: when a dictation is done, Mochi drops out of the mic onto the keys. They work under it.
/// Drawn by the Mac app's own `MochiLayer`, and only there for as long as there is something to see.
final class MochiStage: UIView {
    /// Half of its width, and room for its handle and its light.
    private static let size = Design.Size.mochiDrop, room: CGFloat = 112 // not in shared/design: room around it, only the iPhone needs it
    private static let staysLying = 0.35, fades = 0.28 // not in shared/design: only the iPhone has it

    private enum State { case away, starting, listening, dropped }

    private let motion = WaveMotion()
    /// Beside the mic. In the bar, so not in here: the keys' popups rise over it.
    let wave: SilkWaveView
    /// It is about to land on the keys.
    var onDrop: ((MochiDrop) -> Void)?
    private let model: KeyboardModel
    private let isStill: () -> Bool
    private var state = State.away
    private var mochi: MochiLayer?
    private var link: CADisplayLink?
    private var droppedAt = 0.0
    private var drop: MochiDrop?
    private var landed = 0

    init(model: KeyboardModel, isStill: @escaping () -> Bool = { UIAccessibility.isReduceMotionEnabled }) {
        self.model = model
        self.isStill = isStill
        wave = SilkWaveView(motion: motion, isStill: isStill)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The mic, last on the right.
    private var home: CGPoint {
        CGPoint(x: bounds.width - KeyboardTheme.sideMargin - Design.Size.stripMic / 2 - 2,
                y: KeyboardTheme.stripTop + Design.Size.stripMic / 2 - 1.5)
    }

    private var nextDrop: MochiDrop {
        MochiDrop(from: home, floor: CGPoint(x: bounds.width * 0.6, y: bounds.height - KeyboardTheme.rowHeight / 2 + 4))
    }

    /// Runs again when something it reads in the model changes.
    override func updateProperties() {
        super.updateProperties()
        let new: State = switch model.mic {
        case .recording: .listening
        case .processing: state == .listening || state == .dropped ? .dropped : .away
        default: model.isStarting ? .starting : state == .dropped ? .dropped : .away
        }
        guard new != state else { return }
        state = new
        if new == .listening { wave.come() } else { wave.go() }
        switch new {
        case .away: go()
        case .starting, .listening:
            drop = nil
            mochi?.isHidden = true
            model.showsMochi = false
            guard !isStill() else { break }
            prepare()
            run()
        case .dropped:
            guard let mochi, !isStill() else { return go() }
            let drop = nextDrop
            self.drop = drop
            landed = 0
            droppedAt = CACurrentMediaTime()
            mochi.isHidden = false
            model.showsMochi = true
            onDrop?(drop)
        }
    }

    /// While it listens, so that Mochi is ready when it stops. The first time, the graphics chip needs a moment to learn
    /// how to draw it: not while the keys wait.
    private func prepare() {
        Task { [again = nextDrop.again] in await Thud.prepare(again: again) }
        guard mochi == nil else { return }
        Task { [weak self] in
            let isDrawable = await Task.detached(priority: .userInitiated) { MochiPainter.shared != nil }.value
            guard let self, isDrawable, mochi == nil, state == .starting || state == .listening else { return }
            let mochi = MochiLayer(room: Self.room)
            mochi.sharpness(traitCollection.displayScale)
            mochi.isHidden = true
            layer.addSublayer(mochi)
            self.mochi = mochi
        }
    }

    private func go() {
        link?.invalidate()
        link = nil
        mochi?.removeFromSuperlayer()
        mochi = nil
        drop = nil
        state = .away
        if model.showsMochi { model.showsMochi = false }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { go() }
    }

    private func run() {
        guard window != nil, link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        motion.step(to: model.voice, at: now)
        if wave.alpha > 0 { wave.setNeedsDisplay() }
        guard let mochi, let drop else { return }
        let since = now - droppedAt, at = drop.at(since), out = min(1, max(0, (since - drop.end - Self.staysLying) / Self.fades))
        while landed < drop.hits.count, drop.hits[landed].time <= since {
            model.thud(drop.hits[landed].power)
            landed += 1
        }
        if out >= 1 { return go() }
        var look = MochiLook()
        look.time = Float(since)
        look.phase = Float(motion.phase)
        look.awake = Float(max(0, 1 - since / 0.12))
        look.gone = Float(max(since, 0.001)) // it closes its eyes happily
        look.lean = Float(at.lean)
        look.squash = Float(at.squash)
        look.opacity = Float(min(1, since / 0.05) * (1 - out))
        // It comes out of the mic's sign, which is smaller
        let grown = 1 - pow(1 - min(1, since / 0.16), 3)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mochi.position = at.place
        CATransaction.commit()
        mochi.pose(look, size: Self.size, scale: (0.55 + 0.57 * grown) * (1 - 0.25 * out), voice: motion.level)
    }
}
