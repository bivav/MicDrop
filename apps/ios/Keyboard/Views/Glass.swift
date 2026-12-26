import DictationCore
import SwiftUI

extension View {
    /// Liquid Glass with a shadow that only falls down. The one of iOS also goes up, where it cuts off what is above the
    /// keyboard: a line behind the buttons.
    func barGlass(_ shape: some Shape) -> some View {
        glassEffect(.regular, in: shape).clipShape(shape)
            .background { DownShadow(shape: shape) }
    }

    /// A sign on a round piece of Liquid Glass, with room for a finger around it. iOS makes the glass solid by itself
    /// when the user asked for less transparency or more contrast.
    func glassCircle(isOn: Bool = true) -> some View {
        foregroundStyle(Color.keyboardText)
            .opacity(isOn ? 1 : Design.Opacity.disabledMic)
            .frame(width: Design.Size.stripMic, height: Design.Size.stripMic)
            .barGlass(.circle)
            .frame(width: Design.Size.touchTarget, height: Design.Size.touchTarget)
            .contentShape(Rectangle())
    }

    /// How glass gives in to a finger. Not `.interactive()`: that grows, and iOS cuts off what is above the keyboard.
    func givesIn(_ isPressed: Bool, to size: CGFloat = 0.9) -> some View {
        scaleEffect(isPressed ? size : 1).animation(.spring(duration: 0.22, bounce: 0.35), value: isPressed)
    }
}

extension Animation {
    /// Glass that moves or changes its shape: the same everywhere, so everything that belongs together arrives together.
    static func glass(isStill: Bool) -> Animation { isStill ? .easeOut(duration: 0.15) : .spring(duration: 0.42, bounce: 0.08) } // not in shared/design: a test on the iPhone first
}

extension Transition where Self == GlassTransition {
    /// Out of what is beside it, on that side, and back into it.
    static func glass(from edge: HorizontalEdge? = nil, isStill: Bool) -> GlassTransition { GlassTransition(edge: edge, isStill: isStill) }
}

struct GlassTransition: Transition {
    let edge: HorizontalEdge?
    let isStill: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let isAway = !phase.isIdentity, moves = isAway && !isStill
        content
            .scaleEffect(moves ? edge == nil ? 0.96 : 0.5 : 1, anchor: edge == .leading ? .leading : edge == .trailing ? .trailing : .center)
            .offset(x: !moves ? 0 : edge == .leading ? -6 : edge == .trailing ? 22 : 0)
            .blur(radius: moves ? 5 : 0)
            .opacity(isAway ? 0 : 1)
    }
}

/// Around the shape, not under it: glass shows what is behind it. Nothing of it is above the shape.
private struct DownShadow<S: Shape>: View, Animatable {
    private static var room: CGFloat { 19 }
    var shape: S
    nonisolated var animatableData: S.AnimatableData { get { shape.animatableData } set { shape.animatableData = newValue } }

    var body: some View {
        Canvas { context, size in
            let place = CGRect(x: Self.room, y: 0, width: size.width - 2 * Self.room, height: size.height - Self.room)
            let path = shape.path(in: place)
            var around = Path(CGRect(origin: .zero, size: size))
            around.addPath(path)
            context.clip(to: around, style: FillStyle(eoFill: true))
            context.addFilter(.blur(radius: 5))
            context.fill(path.offsetBy(dx: 0, dy: 5), with: .color(Design.Color.glassShadow.color))
        }
        .mask(alignment: .top) {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                Color.black
            }
        }
        .padding([.horizontal, .bottom], -Self.room)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One of the round buttons in the bar.
struct GlassButton<Icon: View>: View {
    let label: String
    var hint = ""
    var isOn = true
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            icon.glassCircle(isOn: isOn)
        }
        .buttonStyle(AsDrawn())
        .disabled(!isOn)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }
}

/// `.plain` would dim a disabled button a second time.
struct AsDrawn: ButtonStyle {
    var givesIn = true

    func makeBody(configuration: Configuration) -> some View { configuration.label.givesIn(givesIn && configuration.isPressed) }
}

extension View {
    /// A light runs along the word: it is being written.
    func runningLight(isOn: Bool) -> some View { modifier(RunningLight(isOn: isOn)) }
}

private struct RunningLight: ViewModifier {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isOn ? reduceMotion ? 0.6 : 0.35 : 1)
            .overlay {
                if isOn, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1 / 60)) { time in
                        let at = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.1) / 1.1 * 2.2 - 0.6
                        content.mask {
                            LinearGradient(colors: [.clear, .black, .clear], startPoint: UnitPoint(x: at - 0.4, y: 0.5),
                                           endPoint: UnitPoint(x: at + 0.4, y: 0.5))
                                .padding(-10) // the small number is outside
                        }
                    }
                }
            }
    }
}

/// The star that polishes: a large and a small one with four points.
struct StarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 24
        var path = Path()
        func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            // Each side bends in towards the middle: the same curve, turned four times.
            var side: [CGPoint] = [CGPoint(x: 0.12 * r, y: -0.38 * r), CGPoint(x: 0.38 * r, y: -0.12 * r), CGPoint(x: r, y: 0)]
            func at(_ p: CGPoint) -> CGPoint { CGPoint(x: rect.minX + (x + p.x) * unit, y: rect.minY + (y + p.y) * unit) }
            path.move(to: at(CGPoint(x: 0, y: -r)))
            for _ in 0..<4 {
                path.addCurve(to: at(side[2]), control1: at(side[0]), control2: at(side[1]))
                side = side.map { CGPoint(x: -$0.y, y: $0.x) }
            }
            path.closeSubpath()
        }
        star(10, 13.4, 9.2)
        star(19, 5, 4.2)
        return path
    }
}
