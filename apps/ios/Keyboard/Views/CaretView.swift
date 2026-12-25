import Accessibility
import UIKit

/// The cursor in the keyboard's own text fields. Solid while typing, then blinking, like the system's.
final class CaretView: UIView {
    static let width: CGFloat = 2 // not in shared/design: as wide as the system's

    init() {
        super.init(frame: .zero)
        backgroundColor = KeyboardTheme.accent
        layer.cornerRadius = Self.width / 2
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Something was typed: solid again for a moment.
    func restartBlinking() {
        layer.removeAnimation(forKey: "blink")
        guard !AccessibilitySettings.prefersNonBlinkingTextInsertionIndicator else { return }
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0, 1]
        blink.keyTimes = [0, 0.5, 0.6, 0.9, 1]
        blink.duration = 1.1
        blink.repeatCount = .infinity
        layer.add(blink, forKey: "blink")
    }

    /// Layers drop their animations off the screen.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { restartBlinking() }
    }
}
