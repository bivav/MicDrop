import DictationCore
import SwiftUI

/// In the middle while nothing is there: why, with a button that turns it on where that is all it takes.
struct ClipEmpty: View {
    let clips: Clips
    let turnOn: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ContentUnavailableView {
            Label { Text(title) } icon: { ChangingIcon(clips.notice == .notAllowed ? .hand : .copy, size: Design.Size.iconLarge) }
                .font(.system(size: Design.Size.clipEditorText, weight: .semibold))
                .foregroundStyle(Color.keyboardText)
        } description: {
            Text(words).font(.system(size: Design.Size.clipText)).contentTransition(.interpolate)
        } actions: {
            if clips.notice == .off {
                Button(Strings.Clipboard.turnOn, action: turnOn)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.keyboardOnAccent)
                    .buttonStyle(.glassProminent)
                    .tint(.keyboardAccent)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.glass(isStill: reduceMotion), value: clips.notice)
    }

    private var title: String {
        switch clips.notice {
        case .off: Strings.Clipboard.off
        case .noFullAccess, .notAllowed: Strings.Clipboard.notAllowedTitle
        case nil: Strings.Clipboard.emptyTitle
        }
    }

    private var words: String {
        switch clips.notice {
        case .off: Strings.Clipboard.offHint
        case .noFullAccess: Strings.Message.fullAccessOff
        case .notAllowed: Strings.Clipboard.notAllowed
        case nil: Strings.Clipboard.empty
        }
    }
}
