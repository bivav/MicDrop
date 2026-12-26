import DictationCore
import SwiftUI
import UIKit

/// Edits a copied text above the keys, in place of the bar and one row taller. The card that was held becomes the field:
///
/// ```
///  ✕  Edit                           ✓
///  [ Meeting moved to 4 pm on Friday| ]
/// ```
/// The text view only shows the text and says where a tap was. It never gets the focus, which would take it from the app;
/// the keys type into `KeyboardModel.draft`.
final class ClipEditorView: UIView {
    /// Between the bar and the field, and between the field and the keys.
    private static let gap: CGFloat = 4 // not in shared/design: a test on the iPhone first

    private let model: KeyboardModel
    private let id: UUID?
    private let field = UIView()
    private let textView = UITextView()
    private let caret = CaretView()
    private let look = ClipEditorBar.Look()
    private let bar: UIHostingController<ClipEditorBar>
    /// The field is on its way from the card.
    private var isComing = false

    init(model: KeyboardModel) {
        self.model = model
        id = model.draft?.id
        bar = UIHostingController(rootView: ClipEditorBar(model: model, look: look))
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
        field.layer.cornerRadius = ClipCard.corner
        field.clipsToBounds = true
        field.layer.cornerCurve = .continuous
        field.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        field.addSubview(textView)
        addSubview(field)
        textView.addSubview(caret)

        bar.view.backgroundColor = .clear
        bar.safeAreaRegions = []
        addSubview(bar.view)
        draftChanged()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Where VoiceOver lands when it opens.
    var initialFocus: UIView { textView }

    /// Grows out of the card, or is just there. The keyboard has become taller by `rise`: the card and the bar set out from
    /// where they were on the screen.
    func come(from card: CGRect?, rise: CGFloat) {
        bar.view.layoutIfNeeded() // it has its place before it changes
        guard !UIAccessibility.isReduceMotionEnabled else { return look.isOwn = true }
        withAnimation(.glass(isStill: false)) { look.isOwn = true }
        isComing = true
        let place = field.frame, text = textView.frame
        UIView.performWithoutAnimation {
            bar.view.transform = CGAffineTransform(translationX: 0, y: rise)
            guard let card else { return }
            field.frame = card.offsetBy(dx: 0, dy: rise)
            textView.frame.origin.y = (card.height - text.height) / 2
        }
        UIView.animate(springDuration: 0.46, bounce: 0.16, options: .allowUserInteraction) { [self] in // not in shared/design: a test on the iPhone first
            bar.view.transform = .identity
            field.frame = place
            textView.frame = text
        } completion: { [weak self] _ in
            self?.isComing = false
            self?.setNeedsLayout()
        }
    }

    /// The field, to become the card of its text again, and where it is.
    func handOver() -> (id: UUID, field: UIView, place: CGRect)? {
        guard let id, window != nil else { return nil }
        caret.isHidden = true
        return (id, field, field.convert(field.bounds, to: superview))
    }

    // MARK: - Text

    func draftChanged() {
        guard let draft = model.draft else { return }
        if textView.text != draft.text { textView.text = draft.text }
        setNeedsLayout() // a second line needs more room
        layoutIfNeeded()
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
        let edge = KeyboardTheme.sideMargin, strip = KeyboardTheme.stripHeight
        bar.view.bounds.size = CGSize(width: bounds.width, height: strip)
        bar.view.center = CGPoint(x: bounds.midX, y: strip / 2)
        guard !isComing else { return }
        field.frame = CGRect(x: edge, y: strip + Self.gap, width: bounds.width - 2 * edge, height: bounds.height - strip - 2 * Self.gap)
        // Whole lines, in the middle: a line that is cut off is hard to read.
        let line = textView.font?.lineHeight ?? 1, room = field.bounds.height - Design.Size.clipGap
        let needed = textView.sizeThatFits(CGSize(width: field.bounds.width, height: .greatestFiniteMagnitude)).height
        let lines = max(1, min((needed / line).rounded(), (room / line).rounded(.down)))
        let text = CGRect(x: 0, y: (field.bounds.height - lines * line) / 2, width: field.bounds.width, height: lines * line)
        guard textView.frame != text else { return }
        textView.frame = text
        placeCaret()
    }
}

/// ✕ and ✓, where the way back and the mic were, and what this is. It comes as the bar of the clipboard, and turns into this.
private struct ClipEditorBar: View {
    /// Its own, or still that of the clipboard.
    @Observable @MainActor final class Look { var isOwn = false }

    let model: KeyboardModel
    let look: Look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isThere = look.isOwn
        HStack(spacing: 0) {
            Button { answer { $0.closeDraft() } } label: { sign(isThere ? "xmark" : "chevron.backward") }
                .buttonStyle(.glass)
                .frame(width: Design.Size.stripMic, height: Design.Size.stripMic)
                .accessibilityLabel(Strings.Clipboard.cancel)
            ZStack(alignment: .leading) {
                if isThere {
                    Text(Strings.Clipboard.edit).fixedSize().transition(.glass(from: .leading, isStill: reduceMotion)).accessibilityAddTraits(.isHeader)
                } else {
                    Text(Strings.Clipboard.title).fixedSize().transition(.glass(from: .leading, isStill: reduceMotion)).accessibilityHidden(true)
                }
            }
            .font(.system(size: Design.Size.suggestionText, weight: .semibold))
            .foregroundStyle(Color.keyboardText)
            .padding(.leading, 10)
            Spacer(minLength: 0)
            if !isThere {
                Image(systemName: "trash").font(.system(size: 16, weight: .medium)).glassCircle() // not in shared/design: the size of a symbol in its button
                    .padding(.trailing, 6)
                    .transition(.glass(from: .trailing, isStill: reduceMotion))
                    .accessibilityHidden(true)
            }
            Button { answer { $0.saveDraft() } } label: {
                sign(isThere ? "checkmark" : "mic").foregroundStyle(isThere ? Color.keyboardOnAccent : .keyboardText)
            }
            .buttonStyle(.glassProminent)
            .tint(isThere ? .keyboardAccent : Color(KeyboardTheme.characterKey))
            .frame(width: Design.Size.stripMic, height: Design.Size.stripMic)
            .disabled(!model.canSaveDraft)
            .accessibilityLabel(Strings.Clipboard.save)
        }
        .buttonBorderShape(.circle)
        .padding(.horizontal, KeyboardTheme.sideMargin)
        .padding(.top, KeyboardTheme.stripTop)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func sign(_ name: String) -> some View {
        Image(systemName: name)
            .contentTransition(.symbolEffect(.replace))
            .font(.system(size: 16, weight: .semibold)) // not in shared/design: the size of a symbol in its button
            .frame(width: Design.Size.stripMic - 14, height: Design.Size.stripMic - 14) // iOS puts 7 around it
    }

    private func answer(_ action: (KeyboardModel) -> Void) {
        model.keyFeedback(click: true)
        action(model)
    }
}
