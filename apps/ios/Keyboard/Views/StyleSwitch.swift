import DictationCore
import SwiftUI

/// Raw · Balanced · Polish. Closed it is one button, as wide as the word that is chosen: how the next dictation is written, and
/// a tap moves on to the next one, also while it listens. Open, for what was said or typed, it parts like a drop into four:
/// ✕ and one for each word. A tap on a word rewrites the text that way, and one more on Polish a step further: Polish²,
/// Polish³. Over the clipboard it draws together to the round button that leads back.
struct StyleSwitch: View {
    typealias Way = KeyboardModel.Way
    /// None: something else is there, such as word suggestions.
    enum Form { case pill, row, back, none }

    let model: KeyboardModel
    let form: Form
    /// The middle of the star, from the left end of the bar.
    let star: CGFloat
    @State private var isPressed = false
    /// The row as it was last, to roll it up.
    @State private var last: KeyboardModel.RestyleState?
    /// While nothing is shown, the row waits rolled up behind the star, which opens it: the star becomes the cross.
    @State private var isBehindStar = true
    /// What it was before, until a change has been drawn.
    @State private var before = Form.none
    @State private var arrivals = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = form == .none ? last : state, places = Places(state)
        let isRolledUp = form == .none && isBehindStar && !reduceMotion
        let width = isRolledUp || form == .back ? Design.Size.stripMic : isOpen ? places.width : places.closedWidth(shown)
        let moved = isOpen ? 0 : places.closedOffset(shown)
        ZStack(alignment: .leading) {
            ZStack(alignment: .leading) {
                words(places, state, .keyboardText)
                Mark(places: places, chosen: isOpen ? state?.way : nil, from: shown) { words(places, state, .keyboardOnAccent) }
            }
            .offset(x: moved)
            .frame(width: width, alignment: .leading)
            // Words come and go under the sign on the left
            .mask { SoftEnds(left: isOpen ? Design.Size.stripMic : 24) }
            .opacity(form == .back ? 0 : 1)
            Spark(cross: isOpen && !isRolledUp ? 1 : 0)
                .stroke(isOpen && !isRolledUp ? Color.keyboardSecondary : Color.keyboardText,
                        style: StrokeStyle(lineWidth: Design.Size.iconStroke, lineCap: .round, lineJoin: .round))
                .frame(width: isRolledUp ? Spark.asInTheStar : Spark.side, height: isRolledUp ? Spark.asInTheStar : Spark.side)
                .frame(width: Spark.side, height: Spark.side)
                .rotationEffect(.degrees(form == .back ? -90 : 0))
                .scaleEffect(form == .back ? 0.2 : 1)
                .opacity(form == .back ? 0 : 1)
                .offset(x: isOpen && !isRolledUp || form == .back ? 13 : 11) // not in shared/design: where that symbol is
            Image(line: .chevronLeft, size: Design.Size.iconKey).offset(x: -1)
                .foregroundStyle(Color.keyboardText)
                .frame(width: Design.Size.stripMic)
                .scaleEffect(form == .back ? 1 : 0.2)
                .opacity(form == .back ? 1 : 0)
        }
        .frame(width: width, height: Design.Size.stripMic, alignment: .leading)
        .barGlass(Drops(parted: isOpen && !isRolledUp ? 1 : 0, cuts: places.cuts(moved: moved)))
        .accessibilityHidden(true)
        .frame(height: Design.Size.touchTarget)
        .overlay(alignment: .leading) { taps(places, width: width) }
        .padding(.horizontal, MicStripView.air)
        .givesIn(isPressed)
        .offset(x: isRolledUp ? star - MicStripView.air - Design.Size.stripMic / 2 : 0)
        // Where nothing was, it arrives in its place; only the row comes out of the star
        .animation(before == .none && form != .row ? nil : .glass(isStill: reduceMotion), value: form)
        .animation(.glass(isStill: reduceMotion), value: state)
        .animation(.glass(isStill: reduceMotion), value: shown)
        .scaleEffect(form == .none && !isBehindStar && !reduceMotion ? 0.6 : 1, anchor: .leading)
        .animation(before == .none ? nil : .glass(isStill: reduceMotion), value: form)
        .keyframeAnimator(initialValue: 1.0, trigger: arrivals) { glass, size in
            glass.scaleEffect(size, anchor: .leading)
        } keyframes: { _ in
            MoveKeyframe(0.6)
            SpringKeyframe(1, duration: 0.4, spring: Spring(duration: 0.36, bounce: 0.15))
        }
        .opacity(form == .none ? 0 : 1)
        .animation(appearing, value: form)
        .allowsHitTesting(form != .none)
        .onAppear { (isBehindStar, before) = (form == .none || form == .row, form) }
        .onChange(of: form) { old, new in changed(from: old, to: new) }
        .task(id: form) { await goBehindTheStar() }
        .onChange(of: self.state) { _, new in if let new { last = new } }
    }

    private var state: KeyboardModel.RestyleState? { form == .row ? model.restyle : nil }
    private var isOpen: Bool { form == .row || form == .none && isBehindStar }

    /// Rolled up, it lies on the glass of the star. The pill goes and comes in its place.
    private var appearing: Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return switch form {
        case .row: .easeOut(duration: 0.06)
        case .pill, .back: .easeOut(duration: 0.14)
        case .none: isBehindStar ? .easeIn(duration: 0.12).delay(0.26) : .easeOut(duration: 0.14)
        }
    }

    private func changed(from old: Form, to new: Form) {
        isPressed = false
        before = new
        // What had the focus of VoiceOver is gone: the star, or the cross
        if old == .row || new == .row { UIAccessibility.post(notification: .layoutChanged, argument: nil) }
        switch new {
        case .row: isBehindStar = true
        case .pill, .back:
            isBehindStar = false
            if old == .none, !reduceMotion { arrivals += 1 }
        case .none: break
        }
    }

    /// Out of sight: from the place of the pill, once it is gone.
    private func goBehindTheStar() async {
        guard form == .none, !isBehindStar, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
        last = nil
        withTransaction(\.disablesAnimations, true) { isBehindStar = true }
    }

    /// As wide as the row is with this state.
    static func width(of state: KeyboardModel.RestyleState?) -> CGFloat { Places(state).width }

    // MARK: - The words

    private func words(_ places: Places, _ state: KeyboardModel.RestyleState?, _ color: Color) -> some View {
        ZStack(alignment: .leading) {
            ForEach(Way.allCases, id: \.self) { way in
                let number = places.numbers[way] ?? 0, isBusy = state?.isWorking == true
                Text(way.title)
                    .font(Font(Places.font))
                    .foregroundStyle(color)
                    .fixedSize()
                    .overlay(alignment: .topTrailing) {
                        Text(verbatim: "\(max(number, 2))")
                            .font(Font(Places.numberFont))
                            .contentTransition(.numericText(value: Double(number)))
                            .foregroundStyle(color)
                            .fixedSize()
                            .alignmentGuide(.trailing) { $0[.leading] - 1 }
                            .scaleEffect(number > 1 ? 1 : 0.3, anchor: .bottomLeading)
                            .opacity(number > 1 ? 1 : 0)
                    }
                    .runningLight(isOn: isBusy && state?.way == way)
                    .opacity(isBusy && state?.way != way ? 0.4 : 1)
                    .offset(x: places.word(way))
            }
        }
    }

    // MARK: - What can be tapped

    @ViewBuilder private func taps(_ places: Places, width: CGFloat) -> some View {
        if form == .none {
            EmptyView()
        } else if form == .back {
            Button {
                model.keyFeedback(click: true)
                model.showLetters()
            } label: { place(width) }
                .buttonStyle(Unseen { isPressed = $0 })
                .accessibilityLabel(Strings.Clipboard.close)
        } else if let state {
            Button { model.closeStyles() } label: { place(Design.Size.stripMic) }
                .buttonStyle(Unseen())
                .accessibilityLabel(Strings.Strip.closeStyles)
            ForEach(Way.allCases, id: \.self) { way in
                let isChosen = state.way == way, number = places.numbers[way] ?? 0
                Button { model.tapOption(way) } label: { place(places.chip(way).width) }
                    .buttonStyle(Unseen())
                    .disabled(state.isWorking)
                    .offset(x: places.chip(way).minX)
                    .accessibilityLabel(number > 1 ? Strings.Strip.version(option: way.title, number: "\(number)") : way.title)
                    .accessibilityHint(isChosen && way == .raw ? "" : hint(way, isTyped: state.isTyped))
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        } else {
            Button { model.nextStyle() } label: { place(width) }
                .buttonStyle(Unseen { isPressed = $0 })
                .disabled(isRaw || model.isStarting || model.mic == .processing)
                .accessibilityLabel(Strings.Level.spoken(level: shown.title))
                .accessibilityHint(Strings.Level.switchHint)
        }
    }

    private func place(_ width: CGFloat) -> some View {
        Color.clear.frame(width: width, height: Design.Size.touchTarget).contentShape(Rectangle())
    }

    private var isRaw: Bool {
        if case .recording(_, _, true) = model.mic { true } else { false }
    }

    /// While it is closed.
    private var shown: Way { isRaw ? .raw : model.style }

    private func hint(_ way: Way, isTyped: Bool) -> String {
        switch way {
        case .raw: isTyped ? Strings.Strip.typedRawHint : Strings.Strip.rawHint
        case .balanced: Strings.Strip.balancedHint
        case .polish: Strings.Strip.polishHint
        }
    }
}

/// Where everything is, from the left end.
private struct Places {
    static let font = UIFont.systemFont(ofSize: Design.Size.stripButtonText, weight: .semibold)
    static let numberFont = UIFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .bold) // not in shared/design: only the iPhone has it
    /// Between the buttons, and beside the word on each. Before the word when it is closed: the small star.
    static let gap: CGFloat = 6 // not in shared/design: only the iPhone has it
    private static let beside: CGFloat = 11, spark: CGFloat = 29, end: CGFloat = 13 // not in shared/design: only the iPhone has it
    private static let titles = Dictionary(uniqueKeysWithValues: WritingStyle.allCases.map { ($0, wide($0.title, font)) })

    let numbers: [WritingStyle: Int]
    private let chips: [WritingStyle: CGRect]
    let width: CGFloat

    init(_ state: KeyboardModel.RestyleState?) {
        numbers = state?.versions.mapValues(\.count) ?? [:]
        var chips: [WritingStyle: CGRect] = [:], x = Design.Size.stripMic // the cross
        for way in WritingStyle.allCases {
            let number = numbers[way] ?? 0
            let width = (Self.titles[way] ?? 0) + (number > 1 ? Self.wide("\(number)", Self.numberFont) + 1 : 0) + 2 * Self.beside
            chips[way] = CGRect(x: x + Self.gap, y: 0, width: width, height: Design.Size.stripMic)
            x += Self.gap + width
        }
        self.chips = chips
        width = x
    }

    func chip(_ way: WritingStyle) -> CGRect { chips[way] ?? .zero }
    func word(_ way: WritingStyle) -> CGFloat { chip(way).minX + Self.beside }
    func closedWidth(_ way: WritingStyle) -> CGFloat { Self.spark + (Self.titles[way] ?? 0) + Self.end }
    /// How far the words are moved, so that this one is after the small star.
    func closedOffset(_ way: WritingStyle) -> CGFloat { Self.spark - word(way) }
    /// Between the buttons. The one after the cross stays there, the others go along with the words.
    func cuts(moved: CGFloat) -> [CGFloat] {
        [Design.Size.stripMic + Self.gap / 2] + [.raw, .balanced].map { chip($0).maxX + Self.gap / 2 + moved }
    }

    private static func wide(_ text: String, _ font: UIFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }
}

/// One long drop that parts at the cuts: necks between the pieces get thinner until they let go.
private struct Drops: Shape {
    /// 0 is one piece, 1 is all of them on their own.
    var parted: CGFloat
    var cuts: [CGFloat]

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(parted, .init(cuts[0], .init(cuts[1], cuts[2]))) }
        set { (parted, cuts) = (newValue.first, [newValue.second.first, newValue.second.second.first, newValue.second.second.second]) }
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.height / 2, right = rect.width
        // Only where there is room for a round end on both sides, so a word that comes out is a drop first
        var pieces: [(from: CGFloat, to: CGFloat, neck: CGFloat)] = [], from: CGFloat = 0
        for (index, cut) in cuts.enumerated() {
            let a = cut - Places.gap / 2, b = cut + Places.gap / 2
            let room = min(index == 0 ? 8 : a - from - 2 * r, right - b - 2 * r, 8) / 8
            let part = min(1, parted / 0.8) * max(0, room)
            guard part > 0 else { continue }
            pieces.append((from, a, part))
            from = b
        }
        pieces.append((from, right, 1))

        var path = Path(), upper: [(CGPoint, CGPoint, CGPoint, CGPoint)] = []
        func arc(_ x: CGFloat, _ start: CGFloat, _ end: CGFloat) { // around (x, r), 0 is up, to the right
            let k = 4 / 3 * tan((end - start) / 4) * r
            let a = CGPoint(x: x + r * sin(start), y: r - r * cos(start)), b = CGPoint(x: x + r * sin(end), y: r - r * cos(end))
            upper.append((a, CGPoint(x: a.x + k * cos(start), y: a.y + k * sin(start)), CGPoint(x: b.x - k * cos(end), y: b.y - k * sin(end)), b))
        }
        func close() {
            guard let first = upper.first else { return }
            path.move(to: first.0)
            for c in upper { path.addLine(to: c.0); path.addCurve(to: c.3, control1: c.1, control2: c.2) }
            func down(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: 2 * r - p.y) }
            for c in upper.reversed() { path.addLine(to: down(c.3)); path.addCurve(to: down(c.0), control1: down(c.2), control2: down(c.1)) }
            path.closeSubpath()
            upper = []
        }
        var start = -CGFloat.pi / 2
        for (index, piece) in pieces.enumerated() {
            arc(piece.from + r, start, 0)
            guard index + 1 < pieces.count, piece.neck < 1 else {
                arc(piece.to - r, 0, .pi / 2)
                close()
                start = -.pi / 2
                continue
            }
            let angle = piece.neck * 1.25 // at 72° the neck is as thin as nothing
            arc(piece.to - r, 0, angle)
            let a = upper[upper.count - 1].3, x = piece.to + Places.gap / 2, b = CGPoint(x: 2 * x - a.x, y: a.y)
            let turn = CGPoint(x: x, y: min(r, a.y + tan(angle) * (x - a.x)))
            upper.append((a, a.towards(turn, 2 / 3), b.towards(turn, 2 / 3), b))
            start = -angle
        }
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

private extension CGPoint {
    func towards(_ other: CGPoint, _ part: CGFloat) -> CGPoint { CGPoint(x: x + (other.x - x) * part, y: y + (other.y - y) * part) }
}

/// Fills the button that is chosen, from its middle, and is a window on the words in the other colour. It flows from one to
/// the next: the end in front first, the other one follows.
private struct Mark<Words: View>: View {
    let places: Places
    let chosen: WritingStyle?
    /// Nothing is chosen yet: where the first one comes from.
    let from: WritingStyle
    @ViewBuilder let words: Words
    @State private var left: CGFloat = 0
    @State private var right: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var goal: CGRect { places.chip(chosen ?? from) }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.keyboardAccent
            words
        }
        .frame(width: places.width, height: Design.Size.stripMic, alignment: .leading)
        .mask {
            Capsule()
                .scaleEffect(chosen == nil ? 0.001 : 1)
                .padding(.leading, left)
                .padding(.trailing, places.width - right)
        }
        .onAppear { (left, right) = (goal.minX, goal.maxX) }
        .onChange(of: goal) { old, new in
            guard !reduceMotion, chosen != nil, abs(new.midX - old.midX) > 20 else {
                return withAnimation(.glass(isStill: reduceMotion)) { (left, right) = (new.minX, new.maxX) }
            }
            let first = Animation.spring(duration: 0.3, bounce: 0.12), then = Animation.spring(duration: 0.46, bounce: 0.16)
            withAnimation(new.midX > old.midX ? then : first) { left = new.minX }
            withAnimation(new.midX > old.midX ? first : then) { right = new.maxX }
        }
    }
}

/// Words go under the small star and out at the end of the glass without an edge.
private struct SoftEnds: View {
    let left: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: left)
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 5) // not in shared/design: a soft end
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: left > 24 ? 0 : 10) // not in shared/design: a soft end
        }
    }
}

/// The line around a star with four points, which get thinner and turn until they are the arms of a cross.
private struct Spark: Shape {
    static let side: CGFloat = 14 // not in shared/design: the size of a symbol in its button
    /// As large as the star in Lucide's `sparkles`, which it comes out of: that reaches 9.2 of 24 from its middle.
    static let asInTheStar = side * Design.Size.icon * (9.2 / 24) / long
    private static let long: CGFloat = 6

    /// 0 is the star, 1 the cross.
    var cross: CGFloat
    var animatableData: CGFloat { get { cross } set { cross = newValue } }

    func path(in rect: CGRect) -> Path {
        let p = min(max(cross, 0), 1), unit = min(rect.width, rect.height) / Self.side
        let long = (Self.long - p) * unit, middle = 1.5 * (1 - p) * unit
        var path = Path()
        path.move(to: CGPoint(x: 0, y: -long))
        for turn in 0..<4 {
            // From one point in to the middle and out to the next
            let place = CGAffineTransform(rotationAngle: .pi / 2 * CGFloat(turn)), bend = middle + 0.35 * (long - middle)
            path.addQuadCurve(to: CGPoint(x: middle, y: -middle).applying(place), control: CGPoint(x: 0.6 * middle, y: -bend).applying(place))
            path.addQuadCurve(to: CGPoint(x: long, y: 0).applying(place), control: CGPoint(x: bend, y: -0.6 * middle).applying(place))
        }
        path.closeSubpath()
        return path.applying(CGAffineTransform(rotationAngle: .pi * 0.75 * cross)).offsetBy(dx: rect.midX, dy: rect.midY)
    }
}

/// Opens the row: it becomes its cross. While the row is there, there is no star.
struct RowStar: View {
    enum Place { case bar, row, away }

    let model: KeyboardModel
    let place: Place
    /// Where it was before, until a change has been drawn.
    @State private var before = Place.bar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { model.openStyles() } label: {
            Image(line: .sparkles).glassCircle(isOn: isOn)
        }
        .buttonStyle(AsDrawn())
        .disabled(!isOn)
        .scaleEffect(place == .away && !reduceMotion ? 0.5 : 1)
        .blur(radius: place == .away && !reduceMotion ? 5 : 0)
        .opacity(place == .away ? 0 : 1)
        // The glass of the row is where it was, and goes back to there
        .animation(place == .row ? .easeOut(duration: 0.08) : .easeOut(duration: 0.12).delay(before == .row && !reduceMotion ? 0.24 : 0)) {
            $0.opacity(place == .row ? 0 : 1)
        }
        .onAppear { before = place }
        .onChange(of: place) { _, new in before = new }
        .allowsHitTesting(place == .bar)
        .accessibilityHidden(place != .bar)
        .accessibilityLabel(Strings.Strip.rewrite)
        .accessibilityHint(Strings.Strip.rewriteHint)
    }

    private var isOn: Bool { model.canProofread && model.mic == .idle && !model.isFixing }
}

/// Only a place for the finger: what is there is drawn by the glass.
private struct Unseen: ButtonStyle {
    var pressed: (Bool) -> Void = { _ in }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { _, new in pressed(new) }
    }
}
