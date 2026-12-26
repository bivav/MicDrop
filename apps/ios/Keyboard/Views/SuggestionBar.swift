import DictationCore
import SwiftUI
import UIKit

/// The three suggestions in the strip. UIKit labels updated straight from the model, so a keystroke never
/// makes SwiftUI lay the strip out again.
struct SuggestionBar: UIViewRepresentable {
    let model: KeyboardModel

    func makeUIView(context: Context) -> SuggestionBarView {
        let view = SuggestionBarView()
        view.onPick = { [weak model] in model?.pickSuggestion($0) }
        view.show(model.suggestions)
        model.onSuggestionsChange = { [weak view] in view?.show($0) }
        return view
    }

    func updateUIView(_ view: SuggestionBarView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SuggestionBarView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 240, height: KeyboardTheme.stripHeight))
    }
}

final class SuggestionBarView: UIView {
    var onPick: ((String) -> Void)?
    /// Left to right. The best one goes in the middle, the next on its left.
    private let buttons = [WordButton(isBest: false), WordButton(isBest: true), WordButton(isBest: false)]
    private let dividers = [UIView(), UIView()]
    private static let places = [1, 0, 2]

    override init(frame: CGRect) {
        super.init(frame: frame)
        for button in buttons {
            button.addTarget(self, action: #selector(picked(_:)), for: .touchUpInside)
            addSubview(button)
        }
        for divider in dividers {
            divider.backgroundColor = KeyboardTheme.secondaryText.withAlphaComponent(Design.Opacity.divider)
            divider.isUserInteractionEnabled = false
            addSubview(divider)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// `words` best first.
    func show(_ words: [String]) {
        setNeedsLayout()
        for (button, place) in zip(buttons, Self.places) { button.word = place < words.count ? words[place] : nil }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let (widths, scale) = split()
        var x: CGFloat = 0
        for (i, button) in buttons.enumerated() {
            let isShown = i < widths.count && widths[i] > 0
            button.isHidden = !isShown
            if i > 0 {
                dividers[i - 1].isHidden = !isShown || button.word == nil || buttons[i - 1].isHidden
                dividers[i - 1].frame = CGRect(x: x - 0.5, y: bounds.midY - 10, width: 1, height: 20)
            }
            guard isShown else { continue }
            button.scale = scale
            button.frame = CGRect(x: x, y: 0, width: widths[i], height: bounds.height)
            x += widths[i]
        }
    }

    /// A third for each. When a word is too long for that, it gets room from the others, and all of them become smaller
    /// together. Before they can't be read any more, the last one goes.
    private func split() -> (widths: [CGFloat], scale: CGFloat) {
        let third = bounds.width / CGFloat(buttons.count)
        guard buttons.contains(where: { $0.width(at: 1) > third }) else { return (buttons.map { _ in third }, 1) }
        for count in stride(from: buttons.filter { $0.word != nil }.count, to: 0, by: -1) {
            // One word is the best one, which is second
            let shown = buttons.prefix(max(count, 2))
            for scale in stride(from: 1, through: WordButton.smallest, by: -0.05) {
                let widths = shown.map { $0.word == nil || count == 1 && !$0.isBest ? 0 : max(Design.Size.touchTarget, $0.width(at: scale)) }
                let left = bounds.width - widths.reduce(0, +)
                if left >= 0 { return (widths.map { $0 == 0 ? 0 : $0 + left / CGFloat(count) }, scale) }
            }
        }
        return ([0, bounds.width], WordButton.smallest) // cut off in the middle
    }

    @objc private func picked(_ button: WordButton) {
        if let word = button.word { onPick?(word) }
    }
}

private final class WordButton: UIControl {
    /// How small a word can get.
    static let smallest: CGFloat = 0.65 // not in shared/design: only the iPhone has it
    private static let edge: CGFloat = 4 // not in shared/design: only the iPhone has it
    let isBest: Bool
    private let label = UILabel()
    private let font: UIFont
    var scale: CGFloat = 1 {
        didSet { if scale != oldValue { label.font = font.withSize(font.pointSize * scale) } }
    }

    /// What it needs, with the letters so large. Small letters are further apart, so it isn't only the scale.
    func width(at scale: CGFloat) -> CGFloat {
        guard let word else { return 0 }
        return (word as NSString).size(withAttributes: [.font: font.withSize(font.pointSize * scale)]).width.rounded(.up) + 1 + 2 * Self.edge
    }

    var word: String? {
        didSet {
            guard word != oldValue else { return }
            label.text = word
            isEnabled = word != nil
            isAccessibilityElement = word != nil
            accessibilityLabel = word
        }
    }

    init(isBest: Bool) {
        self.isBest = isBest
        font = .systemFont(ofSize: Design.Size.suggestionText, weight: isBest ? .semibold : .regular)
        super.init(frame: .zero)
        layer.cornerRadius = KeyboardTheme.keyCornerRadius
        layer.cornerCurve = .continuous
        label.font = font
        label.textColor = isBest ? KeyboardTheme.text : KeyboardTheme.text.withAlphaComponent(Design.Opacity.otherSuggestion)
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        addSubview(label)
        isEnabled = false
        accessibilityTraits = .button
        accessibilityHint = Strings.Strip.suggestionHint
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? KeyboardTheme.characterKeyPressed.withAlphaComponent(0.6) : .clear }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: Self.edge, dy: 0)
    }
}
