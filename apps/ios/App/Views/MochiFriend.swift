import DictationCore
import SwiftUI
import UIKit

/// Mochi, alive: it wakes up, breathes, blinks and looks around, and leans and looks where the phone is turned. A tap drops
/// it, with the Mac's sound, and it gets up again. Drawn and moved by the Mac app's own code.
struct MochiFriend: View {
    /// Half of its width.
    let size: CGFloat
    /// Says something for so many seconds, whenever `words` changes.
    var words = ""
    var seconds = 1.0
    @State private var drops = 0
    @Environment(Tilt.self) private var tilt: Tilt?

    /// The middle of its head, in the frame.
    nonisolated static let head = UnitPoint(x: 1.7 / 4.4, y: 1.5 / 4.5)

    var body: some View {
        Button { drops += 1 } label: {
            Drawing(size: size, drops: drops, words: words, seconds: seconds, isStill: reduceMotion, tilt: tilt)
                .frame(width: size * 4.4, height: size * 4.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Strings.Home.mochi)
        .accessibilityHint(Strings.Home.mochiHint)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Drawing: UIViewRepresentable {
        let size: CGFloat, drops: Int, words: String, seconds: Double, isStill: Bool, tilt: Tilt?

        func makeUIView(context: Context) -> MochiFriendView {
            let view = MochiFriendView(size: size)
            (view.tilt, view.words) = (tilt, words)
            return view
        }
        func updateUIView(_ view: MochiFriendView, context: Context) {
            view.size = size
            view.seconds = seconds
            view.words = words
            view.isStill = isStill
            view.drops = drops
        }
    }
}

final class MochiFriendView: UIView {
    /// How long it lies there, and how long it takes to get up.
    private static let lies = 0.55, rises = 0.62

    var isStill = false { didSet { if oldValue != isStill { restart() } } }
    var drops = 0 { didSet { if oldValue != drops { drop() } } }
    var words = "" { didSet { if oldValue != words, !oldValue.isEmpty { speaksUntil = CACurrentMediaTime() + seconds } } }
    var seconds = 1.0
    var size: CGFloat { didSet { if oldValue != size { setNeedsLayout() } } }
    weak var tilt: Tilt?

    private var speaksUntil = 0.0
    private let voice = WaveMotion()
    private let mochi: MochiLayer
    private let fall = Fall(floor: 2.05)
    private var link: CADisplayLink?
    private var bornAt = 0.0, droppedAt: Double?, hits = 0
    private let haptic = UIImpactFeedbackGenerator(style: .medium)

    init(size: CGFloat) {
        self.size = size
        mochi = MochiLayer(room: 64 * 8.6)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.addSublayer(mochi)
        registerForTraitChanges([UITraitDisplayScale.self]) { (view: MochiFriendView, _) in view.setNeedsLayout() }
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.didEnterBackgroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(restart), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        mochi.sharpness(traitCollection.displayScale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mochi.position = CGPoint(x: bounds.width * MochiFriend.head.x, y: bounds.height * MochiFriend.head.y)
        CATransaction.commit()
        draw(at: CACurrentMediaTime())
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { bornAt = CACurrentMediaTime() }
        restart()
        Task { [again = fall.bounce] in await Thud.prepare(again: again) }
    }

    /// Only moves while it can be seen.
    @objc private func restart() {
        link?.invalidate()
        link = nil
        guard window != nil, !isStill, UIApplication.shared.applicationState != .background else { return draw(at: CACurrentMediaTime()) }
        let link = CADisplayLink(target: Weak(self), selector: #selector(Weak.tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        setPace()
    }

    /// Breathing needs fewer pictures than falling.
    private func setPace() {
        link?.preferredFrameRateRange = droppedAt == nil ? CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
            : CAFrameRateRange(minimum: 60, maximum: 120, preferred: 60)
    }

    private func drop() {
        guard droppedAt == nil else { return }
        guard !isStill else { return Thud.play() }
        haptic.prepare()
        droppedAt = CACurrentMediaTime()
        hits = 0
        setPace()
    }

    private func draw(at now: Double) {
        let age = now - bornAt
        var look = MochiLook(), place = CGPoint.zero
        look.time = Float(isStill ? 1.0 : age)
        look.awake = isStill ? 1 : Float(min(1, max(0, (age - 0.35) / 0.35)))
        look.lean = isStill ? 0 : Float(0.05 * sin(age * 0.9))
        if !isStill { // it looks somewhere, stays a while, and looks somewhere else
            look.eyes = SIMD2(Float(sin(age * 0.55) * sin(age * 0.21)), Float(0.5 * sin(age * 0.37 + 1)))
            if let tilt { // and where the phone is turned
                let much = Float(min(1, hypot(tilt.x, tilt.y) * 1.6))
                look.eyes = look.eyes * (1 - much) + SIMD2(Float(tilt.x), Float(-tilt.y)) * 1.5 * much
                look.lean -= Float(tilt.x) * 0.22
            }
        }
        voice.step(to: isStill ? 0 : loudness(at: now), at: now)
        look.phase = Float(voice.phase)
        if let droppedAt {
            let t = now - droppedAt, up = (t - fall.end - Self.lies) / Self.rises
            let at = fall.at(min(t, fall.end))
            if up >= 1 {
                self.droppedAt = nil
                setPace()
            } else {
                // Up again with a small jump, past the place where it was and back
                let back = up <= 0 ? 0 : 1 + 2.2 * pow(up - 1, 3) + 1.2 * pow(up - 1, 2)
                place = CGPoint(x: at.place.x * (1 - back), y: at.place.y * (1 - back))
                look.lean = Float(at.lean * (1 - back))
                look.squash = Float(at.squash)
                look.eyes = .zero
                if up < 0.35 { look.gone = Float(max(t, 0.001)) } // its eyes closed, happily
            }
            for (i, time) in [fall.landing, fall.landing + fall.bounce].enumerated() where hits == i && t >= time {
                hits += 1
                if i == 0 { Thud.play() }
                haptic.impactOccurred(intensity: i == 0 ? 1 : 0.4)
            }
        }
        mochi.pose(look, size: size, at: place) { [voice] in voice.level(ago: $0) }
    }

    /// Syllables, a little louder and quieter.
    private func loudness(at now: Double) -> CGFloat {
        let left = speaksUntil - now
        guard left > 0, droppedAt == nil else { return 0 }
        return 0.35 + 0.5 * abs(sin(now * 9.5) * cos(now * 3.1)) * min(1, left * 5)
    }

    /// The link would keep the view, and the view the link.
    @MainActor private final class Weak: NSObject {
        weak var view: MochiFriendView?
        init(_ view: MochiFriendView) { self.view = view }
        @objc func tick(_ link: CADisplayLink) {
            guard let view else { return link.invalidate() }
            view.draw(at: CACurrentMediaTime())
        }
    }
}
