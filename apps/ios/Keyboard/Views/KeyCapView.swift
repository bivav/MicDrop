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

    private let body = CALayer()
    /// What shows of the key's shadow: a fine line below it.
    private let edge = CAShapeLayer()
    private let label = UILabel()
    private let symbolView = UIImageView()
    private let underline = CALayer()
    /// Pink, while a ring of light passes.
    private var light: CALayer?
    private var isPressed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        layer.addSublayer(edge)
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

    /// Something fell on the keys: how far this one goes down and how much pink light is on it, `seconds` in even steps.
    func shake(down: [CGFloat], lit: [Float], seconds: Double) {
        func play(_ path: String, _ values: [Any], on layer: CALayer) {
            let animation = CAKeyframeAnimation(keyPath: path)
            animation.values = values
            animation.duration = seconds
            layer.add(animation, forKey: "shake")
        }
        play("transform.translation.y", down, on: layer)
        let light = light ?? CALayer()
        if self.light == nil {
            light.frame = bounds
            light.cornerRadius = KeyboardTheme.keyCornerRadius
            light.cornerCurve = .continuous
            light.opacity = 0
            layer.insertSublayer(light, above: body)
            self.light = light
        }
        light.backgroundColor = Design.Color.voice.uiColor.cgColor
        play("opacity", lit, on: light)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        // Characters sit a touch above center, like the system keyboard.
        label.frame = b.insetBy(dx: 3, dy: 0).offsetBy(dx: 0, dy: face.isCharacterFont ? -1 : 0)
        symbolView.frame = b
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.frame = b
        light?.frame = b
        underline.frame = CGRect(x: b.midX - 7, y: b.midY + 13, width: 14, height: 2)
        let key = UIBezierPath(roundedRect: b, cornerRadius: KeyboardTheme.keyCornerRadius).cgPath
        var down = CGAffineTransform(translationX: 0, y: 1)
        edge.path = key.copy(using: &down)?.subtracting(key)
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.backgroundColor = fill.resolvedColor(with: traits).cgColor
        edge.fillColor = KeyboardTheme.keyEdge.resolvedColor(with: traits).cgColor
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

    // MARK: - Accessibility

    override func accessibilityActivate() -> Bool {
        onActivate?(key)
        return true
    }
}
