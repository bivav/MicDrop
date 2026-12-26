import CoreMotion
import SwiftUI
import UIKit

/// How the phone is being turned, for depth on Home: what is near moves one way, what is far the other. Turned once and held,
/// everything goes back to its place. Nothing of it is kept, and it only runs while Home is on the screen.
@Observable @MainActor
final class Tilt {
    // not in shared/design: only the iPhone's Home has this
    /// How much a turn counts, and in how many seconds it goes back.
    private static let gain = 2.6, back = 2.4, soft = 11.0

    /// To the right and down, -1...1: where something near goes.
    private(set) var x: CGFloat = 0
    private(set) var y: CGFloat = 0

    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var aim = SIMD2<Double>.zero
    @ObservationIgnored private var shown = SIMD2<Double>.zero
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var startedAt = 0.0

    func start() {
        guard link == nil else { return }
        motion.deviceMotionUpdateInterval = 1 / 60
        if motion.isDeviceMotionAvailable { motion.startDeviceMotionUpdates() } else if !Self.isPretending { return }
        (last, startedAt) = (CACurrentMediaTime(), CACurrentMediaTime())
        let link = CADisplayLink(target: Weak(self), selector: #selector(Weak.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        motion.stopDeviceMotionUpdates()
        (aim, shown, x, y) = (.zero, .zero, 0, 0)
    }

    private func tick() {
        let now = CACurrentMediaTime(), dt = min(0.05, now - last)
        last = now
        if Self.isPretending, !motion.isDeviceMotionActive {
            let t = now - startedAt
            aim = SIMD2(1.1 * sin(t * 1.5), 0.9 * sin(t * 1.05 + 0.6))
        } else if let rate = motion.deviceMotion?.rotationRate {
            step(SIMD2(rate.y, rate.x), dt)
        }
        show(dt)
    }

    /// `rate`: how fast it is turned, to the right and down, in radians a second.
    func step(_ rate: SIMD2<Double>, _ dt: Double) {
        aim = (aim + rate * (dt * Self.gain)) * exp(-dt / Self.back)
        aim.clamp(lowerBound: SIMD2(repeating: -1.4), upperBound: SIMD2(repeating: 1.4))
    }

    func show(_ dt: Double) {
        shown += (aim - shown) * (1 - exp(-dt * Self.soft))
        let new = CGPoint(x: tanh(shown.x), y: tanh(shown.y))
        if abs(new.x - x) > 0.0015 { x = new.x } // still: nothing is drawn again
        if abs(new.y - y) > 0.0015 { y = new.y }
    }

    /// The simulator has no sensors.
    private static var isPretending: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.environment["TRY_OUT_TILT"] != nil
        #else
        false
        #endif
    }

    /// The link would keep it, and it the link.
    @MainActor private final class Weak: NSObject {
        weak var tilt: Tilt?
        init(_ tilt: Tilt) { self.tilt = tilt }
        @objc func tick(_ link: CADisplayLink) {
            guard let tilt else { return link.invalidate() }
            tilt.tick()
        }
    }
}

extension View {
    /// How far it moves when the phone is turned, in points: in front of the screen above 0, behind it below 0.
    func depth(_ points: CGFloat) -> some View { modifier(Depth(points: points)) }
}

private struct Depth: ViewModifier {
    let points: CGFloat
    @Environment(Tilt.self) private var tilt: Tilt?

    func body(content: Content) -> some View {
        content.offset(x: (tilt?.x ?? 0) * points, y: (tilt?.y ?? 0) * points * 0.8)
    }
}
