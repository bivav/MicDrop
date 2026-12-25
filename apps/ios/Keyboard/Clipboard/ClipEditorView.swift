import DictationCore
import UIKit

/// Edits a copied text above the keys, in place of the strip and one row taller:
///
/// ```
///  ✕  Edit                          ✓
///  [ Meeting moved to 4 pm on Friday| ]
/// ```
/// The text view only shows the text and says where a tap was. It never gets the focus, which would take it from the app;
/// the keys type into `KeyboardModel.draft`.
final class ClipEditorView: UIView {
    private let model: KeyboardModel
    private let field = UIView()
    private let textView = UITextView()
    private let caret = CaretView()
    private let title = UILabel()
    private let saveButton = UIButton(type: .custom)
    private let cancelButton = UIButton(type: .custom)

    init(model: KeyboardModel) {
        self.model = model
        super.init(frame: .zero)
        backgroundColor = KeyboardTheme.background

        textView.isEditable = false
        textView.isSelectable = false
        textView.keepsEdgesClear()
        textView.backgroundColor = .clear
        textView.textColor = KeyboardTheme.text
        textView.font = .systemFont(ofSize: Design.Size.clipEditorText)
        textView.textContainerInset = UIEdgeInsets(top: 0, left: Design.Size.clipPadding, bottom: 0, right: Design.Size.clipPadding)
        textView.textContainer.lineFragmentPadding = CaretView.width
        textView.accessibilityLabel = Strings.Clipboard.field
        field.backgroundColor = KeyboardTheme.characterKey
        field.layer.cornerRadius = Design.Size.clipCorner
        field.layer.cornerCurve = .continuous
        field.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        field.addSubview(textView)
        addSubview(field)
        textView.addSubview(caret)

        style(saveButton, symbol: "checkmark", tint: KeyboardTheme.onAccent, fill: KeyboardTheme.accent, label: Strings.Clipboard.save) {
            $0.saveDraft()
        }
        style(cancelButton, symbol: "xmark", tint: KeyboardTheme.text,
              fill: KeyboardTheme.characterKey, label: Strings.Clipboard.cancel) {
            $0.closeDraft()
        }
        title.text = Strings.Clipboard.edit
        title.font = .systemFont(ofSize: Design.Size.suggestionText, weight: .semibold)
        title.textColor = KeyboardTheme.text
        title.accessibilityTraits = .header
        addSubview(title)
        draftChanged()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Where VoiceOver lands when it opens.
    var initialFocus: UIView { textView }

    private func style(_ button: UIButton, symbol: String, tint: UIColor, fill: UIColor, label: String,
                       action: @escaping (KeyboardModel) -> Void) {
        button.setImage(UIImage(systemName: symbol, withConfiguration:
            UIImage.SymbolConfiguration(pointSize: Design.Size.stripMicSymbol, weight: .semibold)), for: .normal)
        button.tintColor = tint
        button.backgroundColor = fill
        button.layer.cornerRadius = Design.Size.stripMic / 2
        button.accessibilityLabel = label
        button.addAction(UIAction { [weak model] _ in
            guard let model else { return }
            model.keyFeedback(click: true)
            action(model)
        }, for: .touchUpInside)
        addSubview(button)
    }

    // MARK: - Text

    func draftChanged() {
        guard let draft = model.draft else { return }
        if textView.text != draft.text { textView.text = draft.text }
        saveButton.isEnabled = draft.canBeSaved
        saveButton.alpha = draft.canBeSaved ? 1 : Design.Opacity.disabledMic
        placeCaret()
        caret.restartBlinking()
    }

    private func placeCaret() {
        guard let draft = model.draft, textView.bounds.width > 0,
              let position = textView.position(from: textView.beginningOfDocument, offset: draft.cursor) else { return }
        textView.layoutIfNeeded()
        let place = textView.caretRect(for: position)
        guard place.minY.isFinite, place.height.isFinite else { return }
        caret.frame = CGRect(x: place.minX, y: place.minY, width: CaretView.width, height: place.height)
        textView.scrollRectToVisible(caret.frame, animated: false)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard let position = textView.closestPosition(to: gesture.location(in: textView)) else { return }
        model.moveDraftCursor(to: textView.offset(from: textView.beginningOfDocument, to: position))
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Design.Size.stripMic, edge = Design.Size.stripPadding, strip = Design.Size.strip
        cancelButton.frame = CGRect(x: edge, y: (strip - side) / 2, width: side, height: side)
        saveButton.frame = CGRect(x: bounds.width - edge - side, y: (strip - side) / 2, width: side, height: side)
        let x = cancelButton.frame.maxX + Design.Size.stripButtonGap
        title.frame = CGRect(x: x, y: 0, width: saveButton.frame.minX - Design.Size.stripButtonGap - x, height: strip)
        field.frame = CGRect(x: edge, y: strip, width: bounds.width - 2 * edge, height: bounds.height - strip - Design.Size.clipGap)
        // Whole lines, with the same room above and below: a line that is cut off is hard to read.
        let line = textView.font?.lineHeight ?? 1, room = field.bounds.height - 2 * Design.Size.clipGap
        let height = min(field.bounds.height, max(1, (room / line).rounded()) * line)
        let text = CGRect(x: 0, y: (field.bounds.height - height) / 2, width: field.bounds.width, height: height)
        guard textView.frame != text else { return }
        textView.frame = text
        placeCaret()
    }
}
