import DictationCore
import SwiftUI

/// Mochi, and below it a sentence. Written another way, the words it keeps go to their new places, and those it leaves out rise
/// and float around Mochi as small pieces of glass, until they are needed again.
struct WordStage<Mochi: View>: View {
    let style: WritingStyle
    /// The part above the sentence. `size` is half of Mochi's width, `middle` where its head is.
    let air: CGFloat, size: CGFloat, middle: CGFloat
    /// The words are there. During the setup they are not.
    let isShown: Bool
    /// The sentence leaves its place to what is below, while the keyboard is open.
    let isAlone: Bool
    @ViewBuilder let mochi: Mochi
    @ScaledMetric(relativeTo: .title) private var letter = 28.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: air)
            ZStack { // the tallest keeps the place
                ForEach(WritingStyle.allCases, id: \.self) { style in
                    Text(Sentence.written(style)).font(.system(size: letter, weight: .bold)).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .hidden()
            .frame(maxWidth: .infinity)
            .frame(height: isAlone ? 0 : nil)
        }
        .overlay {
            Places(air: air, space: letter * 0.25, middle: middle, size: size) {
                mochi.layoutValue(key: Place.self, value: .mochi)
                ForEach(Sentence.words) { word in
                    let order = word.orders[style], spot = Self.spots[(word.spot ?? 0) % Self.spots.count]
                    FloatingWord(text: word.texts[style] ?? word.texts[.raw] ?? "", floats: order == nil, small: 15.5 / letter, letter: letter,
                                 depth: spot.depth, isShown: isShown)
                        .layoutValue(key: Place.self, value: order.map { .line($0) } ?? .air(CGPoint(x: spot.x * size, y: spot.y * size)))
                        .zIndex(order == nil && spot.depth < 0 ? -1 : 1)
                        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.62, bounce: 0.16).delay(Double(word.id % 5) * 0.022), value: style)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Around Mochi, in halves of its width from the middle of its head. In front of it, and smaller ones behind it.
    private static var spots: [(x: CGFloat, y: CGFloat, depth: CGFloat)] {
        [(-1.95, -0.85, 26), (1.75, -0.95, -14), (-2.05, 1.35, 20), (2.25, 0.35, 30), (0.35, -1.75, -20), (-0.85, 2.35, 14), (-2.55, 0.25, -12)]
    }

    private enum Place: Equatable, LayoutValueKey {
        case mochi, line(Int), air(CGPoint)
        static var defaultValue: Place { .mochi }
    }

    /// Words beside each other in the middle, and a new line where one doesn't fit. The others where they float.
    private struct Places: Layout {
        let air: CGFloat, space: CGFloat, middle: CGFloat, size: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let head = CGPoint(x: bounds.midX - 0.4 * size, y: bounds.minY + middle)
            var words: [(order: Int, view: LayoutSubview)] = []
            for view in subviews {
                switch view[Place.self] {
                case .mochi: view.place(at: head, anchor: MochiFriend.head, proposal: .unspecified)
                case .air(let at): view.place(at: CGPoint(x: min(max(head.x + at.x, bounds.minX + 42), bounds.maxX - 42), y: head.y + at.y), anchor: .center, proposal: .unspecified)
                case .line(let order): words.append((order, view))
                }
            }
            var lines: [(width: CGFloat, words: [(view: LayoutSubview, size: CGSize)])] = []
            for (_, view) in words.sorted(by: { $0.order < $1.order }) {
                let size = view.sizeThatFits(.unspecified)
                if let last = lines.last, last.width + space + size.width <= bounds.width + 0.5 {
                    lines[lines.count - 1].width += space + size.width
                    lines[lines.count - 1].words.append((view, size))
                } else {
                    lines.append((size.width, [(view, size)]))
                }
            }
            let high = lines.first?.words.first?.size.height ?? 0, room = bounds.height - air
            for (row, line) in lines.enumerated() {
                var x = bounds.midX - line.width / 2
                let y = bounds.minY + air + (room - high * CGFloat(lines.count)) / 2 + (CGFloat(row) + 0.5) * high
                for word in line.words {
                    word.view.place(at: CGPoint(x: x + word.size.width / 2, y: y), anchor: .center, proposal: .unspecified)
                    x += word.size.width + space
                }
            }
        }
    }
}

/// One word: in the sentence, or on a small piece of glass in the air.
private struct FloatingWord: View {
    let text: String, floats: Bool, small: CGFloat, letter: CGFloat, depth: CGFloat, isShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(text)
            .font(.system(size: letter, weight: .bold))
            .contentTransition(.interpolate)
            .foregroundStyle(.primary.opacity(floats ? 0.65 : 1))
            .fixedSize()
            .background {
                Color.clear
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal, -letter * 0.62)
                    .padding(.vertical, -letter * 0.28)
                    .scaleEffect(floats ? 1 : 0.4)
                    .opacity(floats ? 1 : 0)
            }
            .scaleEffect(floats ? small * (depth < 0 ? 0.84 : 1) : 1)
            .scaleEffect(isShown ? 1 : 0.5)
            .blur(radius: isShown ? floats && depth < 0 ? 0.8 : 0 : 8)
            .opacity(isShown ? 1 : 0)
            .floating(floats && !reduceMotion ? 5 : 0, seconds: 4.4 + abs(depth) * 0.06, from: small * 100 + depth)
            .depth(floats ? depth : 5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Slowly up and down, so many points, as if there were air under it.
    func floating(_ points: CGFloat, seconds: Double, from start: Double) -> some View { modifier(Floating(points: points, seconds: seconds, start: start)) }
}

private struct Floating: ViewModifier, Animatable {
    var points: CGFloat
    let seconds: Double, start: Double
    nonisolated var animatableData: CGFloat { get { points } set { points = newValue } }

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: points < 0.01)) { time in
            content.offset(y: points * sin(time.date.timeIntervalSinceReferenceDate / seconds * 2 * .pi + start))
        }
    }
}

/// What someone says, and how each style writes it, word by word.
enum Sentence {
    struct Word: Identifiable {
        let id: Int
        var texts: [WritingStyle: String], orders: [WritingStyle: Int]
        /// Where it floats, for a word that a style leaves out.
        var spot: Int?
    }

    static func written(_ style: WritingStyle) -> String {
        switch style {
        case .raw: Strings.Home.exampleSaid
        case .balanced: Strings.Home.exampleBalanced
        case .polish: Strings.Home.examplePolish
        }
    }

    static let words: [Word] = {
        var all: [Word] = []
        for style in WritingStyle.allCases {
            for (order, text) in written(style).split(separator: " ").enumerated() {
                let free = all.indices.filter { all[$0].orders[style] == nil }, root = root(of: text)
                // “Can” and “can”, “yesterday” and “yesterday's” are the same word. “Could” takes the place of “can”
                let same = free.first { Self.root(of: all[$0].texts[.raw] ?? "") == root }
                    ?? free.first { Self.root(of: all[$0].texts[.raw] ?? "").first == root.first }
                let index = same ?? all.count
                if same == nil { all.append(Word(id: index, texts: [:], orders: [:])) }
                all[index].texts[style] = String(text)
                all[index].orders[style] = order
            }
        }
        // First those that every other style leaves out: they get the best places
        let left = all.indices.filter { all[$0].orders.count < WritingStyle.allCases.count }.sorted { all[$0].orders.count < all[$1].orders.count }
        for (spot, index) in left.enumerated() { all[index].spot = spot }
        return all
    }()

    private static func root(of word: some StringProtocol) -> String { word.lowercased().replacing("'s", with: "").filter(\.isLetter) }
}
