import DictationCore
import SwiftUI
import UIKit

/// Voice notes that were shared to MicDrop, above the bar: they are read while the answer is typed or said.
///
/// ```
///  ıl|ı Voice note · 7 s            ✕
///  Bholi aaija na, 5 baje tira.
/// ```
struct VoiceNoteCard: View {
    private static let head = Design.Size.touchTarget, side: CGFloat = 13, below: CGFloat = 12 // not in shared/design: only the iPhone has it
    private static let font = UIFont.systemFont(ofSize: Design.Size.voiceNoteText)

    /// With the room above it. As high as its words, up to `voiceNoteLines`.
    static func height(of notes: [DictationRecord], width: CGFloat) -> CGFloat {
        let room = CGSize(width: width - 2 * (KeyboardTheme.sideMargin + side), height: .greatestFiniteMagnitude)
        let words = (words(of: notes) as NSString).boundingRect(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                               attributes: [.font: font], context: nil).height
        return (KeyboardTheme.stripTop + head + min(words, Design.Size.voiceNoteLines * font.lineHeight) + below).rounded(.up)
    }

    static func words(of notes: [DictationRecord]) -> String { notes.map(words).joined(separator: "\n\n") }

    private static func words(of note: DictationRecord) -> String {
        switch note.status {
        case .recording, .pending: Strings.History.writing
        case .transcribeFailed: note.lastError.map(Strings.History.failedWhy) ?? Strings.History.failed
        case .rawOnly, .done: note.cleaned ?? note.raw ?? Strings.History.noText
        case .empty: Strings.History.nothingHeard
        }
    }

    let model: KeyboardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Label(title, systemImage: "waveform")
                    .font(.system(size: Design.Size.stripText, weight: .semibold))
                    .foregroundStyle(Color.keyboardSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if model.notes.contains(where: { $0.status == .transcribeFailed }) {
                    Button(Strings.History.retry) { model.retryNotes() }
                        .font(.system(size: Design.Size.stripButtonText, weight: .semibold))
                        .frame(minWidth: Design.Size.touchTarget, minHeight: Design.Size.touchTarget)
                }
                Button { model.closeNotes() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)) // not in shared/design: the size of a symbol in its button
                        .frame(width: Design.Size.touchTarget, height: Design.Size.touchTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Strings.VoiceNote.close)
            }
            .buttonStyle(.plain)
            .frame(height: Self.head)
            ScrollView {
                Text(Self.words(of: model.notes))
                    .font(Font(Self.font))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, Self.side)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollEdgeEffectHidden() // iOS blurs what is near the edge: the first line
            .padding(.bottom, Self.below)
        }
        .foregroundStyle(Color.keyboardText)
        .padding(.leading, Self.side)
        .background(Color.keyboardKey, in: .rect(cornerRadius: ClipCard.corner, style: .continuous))
        .padding(.horizontal, KeyboardTheme.sideMargin)
        .padding(.top, KeyboardTheme.stripTop)
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        guard let only = model.notes.first, model.notes.count == 1 else { return Strings.VoiceNote.several }
        return Strings.VoiceNote.length(seconds: Int(only.duration.rounded()))
    }
}
