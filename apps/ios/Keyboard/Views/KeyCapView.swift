import DictationCore
import UIKit

/// What a key shows. Applying an equal face is a no-op, so only keys whose look changed are touched.
struct KeyFace: Equatable {
    enum Fill { case character, special, primary }
    enum Tint { case text, secondary, onAccent }

    var text: String?
    var symbol: String?
    var isCharacterFont = false
    var tint: Tint = .text
    var fill: Fill = .special
    /// Caps lock: a small line under the symbol.
    var underline = false
    var isSelected = false
    var accessibilityLabel: String?
}

/// One drawn key. Purely visual: touches go to `KeyboardGridView` (user interaction is off).
/// VoiceOver activation calls `onActivate`.
final class KeyCapView: UIView {
    private(set) var key: Key = .space
    private(set) var face = KeyFace()
    var onActivate: ((Key) -> Void)?

    /// The key's fill, inset 0.5 pt from the top so the layer behind it shows as a fine top highlight.
    private let body = CALayer()
    private let label = UILabel()
    private let symbolView = UIImageView()
    private let underline = CALayer()
    private var isPressed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        layer.cornerRadius = KeyboardTheme.keyCornerRadius
        layer.cornerCurve = .continuous
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 0
        layer.shadowOpacity = 1
        body.cornerRadius = KeyboardTheme.keyCornerRadius
        body.cornerCurve = .continuous
        layer.addSublayer(body)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        addSubview(label)
        symbolView.contentMode = .center
        addSubview(symbolView)
        underline.cornerRadius = 1
        underline.isHidden = true
        layer.addSublayer(underline)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.applyColors() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(key: Key, face: KeyFace) {
        let keyChanged = key != self.key
        self.key = key
        if keyChanged { isPressed = false }
        guard keyChanged || face != self.face else { return }
        let old = self.face
        self.face = face
        if face.text != old.text || face.isCharacterFont != old.isCharacterFont || keyChanged {
            label.text = face.text
            label.font = face.isCharacterFont ? KeyboardTheme.characterFont : KeyboardTheme.specialFont
        }
        // The label's vertical offset depends on the font kind.
        if face.isCharacterFont != old.isCharacterFont { setNeedsLayout() }
        if face.symbol != old.symbol || keyChanged {
            symbolView.image = face.symbol.flatMap { UIImage(systemName: $0, withConfiguration: KeyboardTheme.symbolConfiguration) }
        }
        let tint = Self.color(face.tint)
        label.textColor = tint
        symbolView.tintColor = tint
        accessibilityLabel = face.accessibilityLabel
        isAccessibilityElement = face.accessibilityLabel != nil
        accessibilityTraits = face.isSelected ? [.keyboardKey, .selected] : .keyboardKey
        applyColors()
    }

    func setPressed(_ pressed: Bool) {
        guard pressed != isPressed else { return }
        isPressed = pressed
        applyColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        // Characters sit a touch above center, like the system keyboard.
        label.frame = b.insetBy(dx: 3, dy: 0).offsetBy(dx: 0, dy: face.isCharacterFont ? -1 : 0)
        symbolView.frame = b
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.frame = CGRect(x: 0, y: 0.5, width: b.width, height: max(0, b.height - 0.5))
        underline.frame = CGRect(x: b.midX - 7, y: b.midY + 13, width: 14, height: 2)
        layer.shadowPath = UIBezierPath(roundedRect: b, cornerRadius: KeyboardTheme.keyCornerRadius).cgPath
        CATransaction.commit()
    }

    /// Layer colors don't follow traits on their own, so resolve them here (on face, press and trait changes).
    private func applyColors() {
        let traits = traitCollection
        let fill: UIColor = switch (face.fill, isPressed) {
        case (.character, false): KeyboardTheme.characterKey
        case (.character, true): KeyboardTheme.characterKeyPressed
        case (.special, false): KeyboardTheme.specialKey
        case (.special, true): KeyboardTheme.specialKeyPressed
        case (.primary, false): KeyboardTheme.accent
        case (.primary, true): KeyboardTheme.accentPressed
        }
        let resolvedFill = fill.resolvedColor(with: traits)
        let highlight = KeyboardTheme.keyHighlight.resolvedColor(with: traits)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.backgroundColor = resolvedFill.cgColor
        // The 0.5 pt strip above `body`: the fill with the highlight laid over it.
        layer.backgroundColor = Self.blend(highlight, over: resolvedFill).cgColor
        layer.shadowColor = KeyboardTheme.keyShadow.resolvedColor(with: traits).cgColor
        underline.backgroundColor = Self.color(face.tint).resolvedColor(with: traits).cgColor
        underline.isHidden = !face.underline
        CATransaction.commit()
    }

    private static func color(_ tint: KeyFace.Tint) -> UIColor {
        switch tint {
        case .text: KeyboardTheme.text
        case .secondary: KeyboardTheme.secondaryText
        case .onAccent: KeyboardTheme.onAccent
        }
    }

    private static func blend(_ top: UIColor, over bottom: UIColor) -> UIColor {
        var (tr, tg, tb, ta): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (br, bg, bb, ba): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        top.getRed(&tr, green: &tg, blue: &tb, alpha: &ta)
        bottom.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return UIColor(red: tr * ta + br * (1 - ta), green: tg * ta + bg * (1 - ta), // not in shared/design: mixed from two that are
                       blue: tb * ta + bb * (1 - ta), alpha: ba)
    }

    // MARK: - Accessibility

    override func accessibilityActivate() -> Bool {
        onActivate?(key)
        return true
    }
}
