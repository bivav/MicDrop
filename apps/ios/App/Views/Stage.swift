import DictationCore
import SwiftUI

/// Behind Home: soft light that drifts, and goes the other way when the phone is turned, because it is far away.
struct StageLight: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion || scenePhase != .active)) { time in
            let t = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            let base = Design.Color.stage.color, glow = Design.Color.stageGlow.color, warm = Design.Color.stageWarm.color, cool = Design.Color.stageCool.color
            MeshGradient(width: 3, height: 4, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, wave(0.26, 0.05, t * 0.31)], [wave(0.5, 0.12, t * 0.23), wave(0.26, 0.05, t * 0.27 + 1)], [1, wave(0.3, 0.06, t * 0.29 + 2)],
                [0, wave(0.58, 0.05, t * 0.25 + 3)], [wave(0.5, 0.14, t * 0.19 + 4), wave(0.56, 0.05, t * 0.21)], [1, wave(0.54, 0.05, t * 0.33)],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: [
                cool, base, warm,
                base, glow, base,
                warm, base, cool,
                base, base, base,
            ])
        }
        .padding(-40)
        .depth(-22)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func wave(_ middle: Float, _ far: Float, _ t: Double) -> Float { middle + far * Float(sin(t)) }
}

/// The spotlight on Mochi, and the pool of light on the floor where it lands. `size` is half of Mochi's width.
struct Spotlight: View {
    let size: CGFloat, middle: CGFloat, floor: CGFloat

    var body: some View {
        GeometryReader { space in
            let x = space.size.width / 2
            ZStack {
                Beam(from: size * 1.2, to: size * 3.0)
                    .fill(LinearGradient(colors: [Design.Color.beam.color, Design.Color.beam.color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 6.4, height: floor + 120)
                    .blur(radius: 26)
                    .position(x: x, y: (floor + 120) / 2 - 120)
                    .depth(-16)
                Ellipse()
                    .fill(RadialGradient(colors: [Design.Color.beam.color, Design.Color.beam.color.opacity(0)], center: .center, startRadius: 0, endRadius: size * 2.7))
                    .frame(width: size * 5.4, height: size * 5.4)
                    .scaleEffect(y: 0.2)
                    .position(x: x, y: floor)
                    .depth(-6)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Beam: Shape {
        let from: CGFloat, to: CGFloat
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.midX - from, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX + from, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX + to, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.midX - to, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}
