import DictationCore
import UIKit

/// The mic drop: a small hop out of its button, down onto the lowest row of keys, and bounces that lose their strength. It also
/// comes into the button that way, without the hop. In points and seconds.
struct MochiDrop {
    struct Hit { let time: Double, place: CGPoint, power: Double }

    private static let pull = 2500.0, springy = 0.4 // not in shared/design: how it falls, as in Android's Moves.kt
    /// How it leans when it lies on the keys.
    static let lying = -0.783 // not in shared/design: how it falls, as in Android's Moves.kt
    let from: CGPoint, floor: CGPoint
    private let hop: Double, first: Double, last: Double
    private(set) var hits: [Hit] = []
    /// It lies still.
    private(set) var end = 0.0
    /// From the first landing to the second.
    var again: Double { hits.count > 1 ? hits[1].time - hits[0].time : 0 }

    /// `leans`: at first, and when it is there.
    init(from: CGPoint, floor: CGPoint, hop: Double = 150, leans: (first: Double, last: Double) = (MochiSeat.lean, lying)) { // not in shared/design: how it falls, as in Android's Moves.kt
        (self.from, self.floor, self.hop, first, last) = (from, floor, hop, leans.first, leans.last)
        let deep = max(0, Double(floor.y - from.y))
        var speed = (hop * hop + 2 * Self.pull * deep).squareRoot(), times: [Double] = [(hop + speed) / Self.pull]
        while speed * Self.springy > 60 {
            speed *= Self.springy
            times.append(times[times.count - 1] + 2 * speed / Self.pull)
        }
        end = times[times.count - 1]
        hits = times.enumerated().map { Hit(time: $1, place: CGPoint(x: across($1), y: floor.y), power: pow(Self.springy, Double($0))) }
    }

    private func across(_ t: Double) -> CGFloat {
        from.x + (floor.x - from.x) * CGFloat(1 - pow(1 - min(1, t / max(end, 0.001)), 1.25))
    }

    func at(_ t: Double) -> (place: CGPoint, lean: Double, squash: Double) {
        let squash = hits.reduce(1) { $0 - 0.24 * $1.power * exp(-pow((t - $1.time - 0.012) / 0.04, 2)) }, landing = hits[0].time
        if t < landing {
            let part = t / landing
            return (CGPoint(x: across(t), y: Double(from.y) - hop * t + Self.pull / 2 * t * t), first + (last - first) * part * part, squash)
        }
        guard let i = hits.lastIndex(where: { $0.time <= t }), i + 1 < hits.count else { return (floor, last, squash) }
        let since = t - hits[i].time, long = hits[i + 1].time - hits[i].time
        return (CGPoint(x: across(t), y: Double(floor.y) - Self.pull / 2 * since * (long - since)), last - 0.9 * long * sin(.pi * since / long), squash)
    }
}

/// Where Mochi sits while it listens: in the place of the mic, as high as its button.
enum MochiSeat {
    /// Half of its width, and how it leans there.
    static let size = Design.Size.mochiSeat, lean = -0.25 // not in shared/design: how it moves, as in Android's Moves.kt

    /// The middle of its head: its handle goes down to the right, as far as the button is round there.
    static func place(in width: CGFloat) -> CGPoint {
        CGPoint(x: width - KeyboardTheme.sideMargin - Design.Size.stripMic / 2 - 1.2 * size,
                y: KeyboardTheme.stripTop + Design.Size.stripMic / 2 - 0.66 * size)
    }
}

/// Mochi on the keyboard. A tap on the mic drops it into its button, where it sits while it listens. When the dictation is done, it
/// drops from there onto the keys, in front of the whole keyboard. They work under it. Drawn by the Mac app's own `MochiLayer`, and
/// only there for as long as there is something to see.
final class MochiStage: UIView {
    /// Half of its width on the keys, when it has grown, and room for its handle and its light.
    private static let size = Design.Size.mochiDrop * 1.12, room: CGFloat = 112 // not in shared/design: room around it, only the iPhone needs it
    private static let staysLying = 0.35, fades = 0.28, wakes = 0.25, leaves = 0.16 // not in shared/design: how it moves, as in Android's MochiStage.kt

    private enum State { case away, starting, listening, dropped }
    /// It comes and then sits there, drops onto the keys, or gets small until it is gone.
    private enum Way { case comes, drops, leaves }

    private let motion = WaveMotion()
    /// Beside the mic. In the bar, so not in here: the keys' popups rise over it.
    let wave: SilkWaveView
    /// Over the wave and as large as this one: Mochi is in there while it listens, for the same reason.
    let seat = UIView()
    /// It is about to land on the keys.
    var onDrop: ((MochiDrop) -> Void)?
    private let model: KeyboardModel
    private let isStill: () -> Bool
    private var state = State.away, waves = false
    private var mochi: MochiLayer?
    private var link: CADisplayLink?
    private var way: Way?
    private var path: MochiDrop?
    /// When it came, when it went on its way, and the last picture.
    private var cameAt = 0.0, beganAt = 0.0, last = 0.0
    private var landed = 0, awake = 0.0
    private var place = CGPoint.zero, lean = MochiSeat.lean

    init(model: KeyboardModel, isStill: @escaping () -> Bool = { UIAccessibility.isReduceMotionEnabled }) {
        self.model = model
        self.isStill = isStill
        wave = SilkWaveView(motion: motion, isStill: isStill)
        super.init(frame: .zero)
        for view in [self, seat] {
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Without keys there is nothing to land on: it falls out of the keyboard, and is heard below.
    private func drop(from place: CGPoint, lean: Double) -> MochiDrop {
        if model.isBare {
            return MochiDrop(from: place, floor: CGPoint(x: place.x - 34, y: bounds.height + 60), hop: 110, leans: (lean, MochiDrop.lying)) // not in shared/design: how it falls, as in Android's MochiStage.kt
        }
        return MochiDrop(from: place, floor: CGPoint(x: bounds.width * 0.6, y: bounds.height - KeyboardTheme.rowHeight / 2 + 4), leans: (lean, MochiDrop.lying))
    }

    /// Runs again when something it reads in the model changes.
    override func updateProperties() {
        super.updateProperties()
        let new: State = switch model.mic {
        case .recording: .listening
        case .processing: state == .listening || state == .dropped ? .dropped : .away
        default:
            if model.isStarting { .starting } else if model.isListening { .listening }
            else { state == .dropped || state == .listening && (model.isTappedOff || model.sentences > 0) ? .dropped : .away }
        }
        if model.showsWave != waves {
            waves.toggle()
            if waves { wave.come() } else { wave.go() }
        }
        guard new != state else { return }
        state = new
        switch new {
        case .away: leave()
        case .starting, .listening:
            prepare()
            run()
            come()
        case .dropped:
            guard let mochi, way == .comes, !isStill() else { return go() }
            let drop = drop(from: place, lean: lean)
            begin(.drops, drop)
            layer.addSublayer(mochi) // in front of the keys
            onDrop?(drop)
        }
    }

    /// The first time, the graphics chip needs a moment to learn how to draw it: not while the keys wait. The mic is there until then.
    private func prepare() {
        let sits = MochiSeat.place(in: bounds.width)
        if !isStill() { Task { [again = drop(from: sits, lean: MochiSeat.lean).again] in await Thud.prepare(again: again) } }
        guard mochi == nil else { return }
        Task { [weak self] in
            let isDrawable = await Task.detached(priority: .userInitiated) { MochiPainter.shared != nil }.value
            guard let self, isDrawable, mochi == nil, state == .starting || state == .listening else { return }
            let mochi = MochiLayer(room: Self.room)
            mochi.sharpness(traitCollection.displayScale)
            self.mochi = mochi
            come()
        }
    }

    private func come() {
        guard let mochi, way != .comes else { return }
        let sits = MochiSeat.place(in: bounds.width)
        // All of it is above the keyboard at first, where iOS shows nothing
        begin(.comes, MochiDrop(from: CGPoint(x: sits.x, y: -3 * MochiSeat.size), floor: sits, hop: 0, leans: (0.2, MochiSeat.lean))) // not in shared/design: how it falls, as in Android's Moves.kt
        (cameAt, awake) = (beganAt, 0)
        seat.layer.addSublayer(mochi)
        model.showsMochi = true
        tick()
    }

    private func leave() {
        guard way == .comes, !isStill() else { return go() }
        begin(.leaves, nil)
    }

    private func begin(_ way: Way, _ path: MochiDrop?) {
        (self.way, self.path, landed, beganAt) = (way, path, 0, CACurrentMediaTime())
    }

    private func go() {
        link?.invalidate()
        link = nil
        mochi?.removeFromSuperlayer()
        mochi = nil
        way = nil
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
        link.preferredFrameRateRange = isStill() ? CAFrameRateRange(minimum: 8, maximum: 10, preferred: 10)
            : CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        let now = CACurrentMediaTime(), isStill = isStill(), passed = min(0.05, now - last)
        last = now
        motion.step(to: isStill ? 0 : model.voice, at: now)
        if wave.alpha > 0, !isStill { wave.setNeedsDisplay() }
        guard let mochi, let way else { return }
        let since = now - beganAt, age = now - cameAt
        var look = MochiLook(), size = MochiSeat.size
        look.time = Float(isStill ? 1 : age)
        look.phase = Float(motion.phase)
        switch way {
        case .comes:
            if state == .listening { awake = isStill ? 1 : min(1, awake + passed / Self.wakes) }
            look.awake = Float(awake)
            let seat = MochiSeat.place(in: bounds.width)
            guard let path, !isStill else {
                (place, lean) = (seat, MochiSeat.lean)
                break
            }
            let at = path.at(since), sits = min(1, max(0, (since - path.end) / 0.5))
            // The button is elsewhere when the phone was turned meanwhile
            place = CGPoint(x: at.place.x + seat.x - path.floor.x, y: at.place.y + seat.y - path.floor.y)
            lean = at.lean + sits * 0.05 * sin(age * 1.4) // it sways a little
            look.squash = Float(at.squash)
            look.eyes = SIMD2(Float(0.8 * sin(age * 0.9) * sin(age * 0.35)), Float(0.4 * sin(age * 0.6 + 1)))
        case .drops:
            guard let path else { return go() }
            let at = path.at(since), out = min(1, max(0, (since - path.end - Self.staysLying) / Self.fades))
            while landed < path.hits.count, path.hits[landed].time <= since {
                model.thud(path.hits[landed].power)
                landed += 1
            }
            if out >= 1 { return go() }
            (place, lean) = (at.place, at.lean)
            look.awake = Float(awake * max(0, 1 - since / 0.12))
            look.gone = Float(max(since, 0.001)) // it closes its eyes happily
            look.squash = Float(at.squash)
            look.opacity = Float(1 - out)
            size += (Self.size - size) * (1 - pow(1 - min(1, since / 0.16), 3))
            size *= 1 - 0.25 * out
        case .leaves:
            let part = since / Self.leaves
            if part >= 1 { return go() }
            look.awake = Float(awake)
            size *= 1 - part * part
        }
        look.lean = Float(lean)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mochi.position = place
        CATransaction.commit()
        mochi.pose(look, size: size, voice: motion.level)
    }
}
