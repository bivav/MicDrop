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
        for (button, place) in zip(buttons, Self.places) { button.word = place < words.count ? words[place] : nil }
        dividers[0].isHidden = words.count < 2
        dividers[1].isHidden = words.count < 3
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / 3
        for (i, button) in buttons.enumerated() {
            button.frame = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: bounds.height)
        }
        for (i, divider) in dividers.enumerated() {
            divider.frame = CGRect(x: CGFloat(i + 1) * width - 0.5, y: bounds.midY - 10, width: 1, height: 20)
        }
    }

    @objc private func picked(_ button: WordButton) {
        if let word = button.word { onPick?(word) }
    }
}

private final class WordButton: UIControl {
    private let label = UILabel()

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
        super.init(frame: .zero)
        layer.cornerRadius = KeyboardTheme.keyCornerRadius
        layer.cornerCurve = .continuous
        label.font = .systemFont(ofSize: Design.Size.suggestionText, weight: isBest ? .semibold : .regular)
        label.textColor = isBest ? KeyboardTheme.text : KeyboardTheme.text.withAlphaComponent(Design.Opacity.otherSuggestion)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.65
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
        label.frame = bounds.insetBy(dx: 4, dy: 0)
    }
}
