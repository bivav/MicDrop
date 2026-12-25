import DictationCore
import SwiftUI

/// Top strip: word suggestions while typing, the level pill or dictation status on the left; the clipboard, Fix and the mic
/// on the right. Over the clipboard panel: the way back, its name, the bin and the mic.
struct MicStripView: View {
    let model: KeyboardModel
    /// Resets on its own when the touch ends or is cancelled, so a cancelled hold can't fire later.
    @GestureState private var isPressing = false
    @State private var pressTask: Task<Void, Never>?
    @State private var longPressFired = false

    var body: some View {
        HStack(spacing: Design.Size.stripGap) {
            if model.canCancel {
                cancelButton.transition(.opacity)
            } else if model.mode == .clipboard {
                backButton
            }
            status
            if !model.showsSuggestions && (model.restyle == nil || model.mode == .clipboard) { Spacer(minLength: 0) }
            HStack(spacing: Design.Size.stripButtonGap) {
                if model.offersClipboard {
                    circleButton("clipboard", label: Strings.Clipboard.title) { model.openClipboard() }
                }
                if model.mode == .clipboard {
                    circleButton("trash", isOn: model.clips.canClear, label: Strings.Clipboard.clear) { model.clips.askToClear() }
                } else if showsProofread {
                    proofreadSlot.transition(.opacity)
                } else if showsFixButton {
                    fixButton
                }
                micButton
            }
            // A gap, or Fix would look like a fourth suggestion.
            .padding(.leading, model.showsSuggestions ? Design.Size.stripButtonGap : 0)
        }
        .padding(.horizontal, Design.Size.stripPadding)
        .animation(.easeOut(duration: 0.15), value: model.canCancel)
        .animation(.easeOut(duration: 0.15), value: showsProofread)
    }

    private var cancelButton: some View {
        Button { model.cancelDictation() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.keyboardSecondary)
                .frame(width: Design.Size.touchTarget, height: Design.Size.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Strings.Voice.cancel)
    }

    // MARK: - Status

    @ViewBuilder private var status: some View {
        switch model.mic {
        case _ where model.showsSuggestions:
            SuggestionBar(model: model)
        case .recording(let seconds, _, let raw):
            HStack(spacing: 8) {
                LevelBars(levels: model.levels)
                    .foregroundStyle(Color.keyboardAccent)
                Text(Self.clock(seconds))
                    .font(.system(size: Design.Size.stripText).monospacedDigit())
                if raw {
                    Text(Strings.Level.raw)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.keyboardSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.keyboardSecondary.opacity(0.18)))
                }
            }
            .foregroundStyle(Color.keyboardText)
        case .processing:
            chip(Strings.Strip.processing)
        case .needsSetup(let message), .error(let message):
            chip(message)
        case .idle:
            if model.mode == .clipboard {
                Text(Strings.Clipboard.title)
                    .font(.system(size: Design.Size.suggestionText, weight: .semibold))
                    .foregroundStyle(Color.keyboardText)
                    .accessibilityAddTraits(.isHeader)
            } else if let state = model.restyle {
                restyleRow(state)
            } else {
                levelPill
            }
        }
    }

    private func restyleRow(_ state: KeyboardModel.RestyleState) -> some View {
        RestyleChips(model: model, state: state)
    }

    // MARK: - Clipboard

    private var backButton: some View {
        Button {
            model.keyFeedback(click: true)
            model.showLetters()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: Design.Size.stripMicSymbol, weight: .semibold))
                .foregroundStyle(Color.keyboardText)
                .frame(width: Design.Size.touchTarget, height: Design.Size.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Strings.Clipboard.close)
    }

    /// The clipboard and its bin: as large as the mic, in the soft fill of Fix.
    private func circleButton(_ symbol: String, isOn: Bool = true, label: String, action: @escaping () -> Void) -> some View {
        Button {
            model.keyFeedback(click: true)
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: Design.Size.stripMicSymbol, weight: .medium))
                .foregroundStyle(Color.keyboardAccent)
                .frame(width: Design.Size.stripMic, height: Design.Size.stripMic)
                .background(Circle().fill(Color.keyboardAccent.opacity(Design.Opacity.sideButton)))
                .opacity(isOn ? 1 : Design.Opacity.disabledMic)
                .frame(minHeight: Design.Size.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(AsDrawn())
        .disabled(!isOn)
        .accessibilityLabel(label)
    }

    // MARK: - Fix typos

    /// A spinner while fixing, then Undo.
    private var showsProofread: Bool { model.mic == .idle && model.restyle == nil && model.proofread != nil }

    /// Otherwise "Fix", always in the same place beside the mic, dimmed while there is nothing to fix.
    private var showsFixButton: Bool {
        switch model.mic {
        case .idle, .error: true
        case .needsSetup: model.showsSuggestions
        case .recording, .processing: false
        }
    }

    @ViewBuilder private var proofreadSlot: some View {
        switch model.proofread {
        case .fixing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini).tint(Color.keyboardAccent)
                chip(Strings.Strip.fixing)
            }
        case .undo:
            sideButton(Strings.Strip.undo, hint: Strings.Strip.undoHint) { model.undoProofread() }
        case nil:
            EmptyView()
        }
    }

    private var fixButton: some View {
        sideButton(Strings.Strip.fix, isOn: canFixTypos, hint: Strings.Strip.fixHint) { model.fixTypos() }
            .accessibilityLabel(Strings.Strip.fixSpoken)
    }

    private var canFixTypos: Bool { model.canProofread && model.mic == .idle && model.restyle?.pending == nil }

    /// As tall as the mic beside it, so "Fix" is a matching circle ("Undo" is a little wider), but in the soft
    /// fill: the mic stays the main button. Fainter while there is nothing to do.
    private func sideButton(_ title: String, isOn: Bool = true, hint: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: Design.Size.stripButtonText, weight: .semibold))
                .foregroundStyle(isOn ? Color.keyboardAccent : Color.keyboardSecondary.opacity(Design.Opacity.sideButtonOffText))
                .fixedSize()
                .padding(.horizontal, 9)
                .frame(minWidth: Design.Size.stripMic)
                .frame(height: Design.Size.stripMic)
                .background(Capsule().fill(Color.keyboardAccent.opacity(isOn ? Design.Opacity.sideButton : Design.Opacity.sideButtonOff)))
                .frame(minHeight: Design.Size.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    private var levelTitle: String { model.hasCustomPrompt ? Strings.Level.custom : model.cleanupLevel.title }

    private var levelPill: some View {
        Button { model.cycleCleanupLevel() } label: {
            Text(Strings.Level.pill(level: levelTitle))
                .font(.system(size: Design.Size.stripText, weight: .semibold))
                .foregroundStyle(Color.keyboardAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.keyboardAccent.opacity(Design.Opacity.pill)))
                .frame(minHeight: Design.Size.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Strings.Level.spoken(level: levelTitle))
        .accessibilityHint(model.hasCustomPrompt ? Strings.Level.customHint : Strings.Level.switchHint)
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: Design.Size.stripText))
            .foregroundStyle(Color.keyboardSecondary)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
    }

    private static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - Mic button

    private var isEnabled: Bool {
        switch model.mic {
        case .needsSetup, .processing: false
        default: true
        }
    }

    private var isRecording: Bool {
        if case .recording = model.mic { true } else { false }
    }

    /// 0...1 glow strength from the live mic level while recording.
    private var glow: CGFloat {
        guard case .recording(_, let level, _) = model.mic else { return 0 }
        return min(1, sqrt(CGFloat(max(0, level))) * 1.8)
    }

    private var micButton: some View {
        ZStack {
            if isRecording {
                // Recording: a ring that glows with the voice.
                Circle().fill(Color.keyboardAccent.opacity(0.12))
                Circle()
                    .strokeBorder(Color.keyboardAccent, lineWidth: 2)
                    .shadow(color: Color.keyboardAccent.opacity(0.3 + 0.6 * glow), radius: 1 + 7 * glow)
                Image(systemName: "stop.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.keyboardAccent)
            } else {
                Circle().fill(Color.keyboardAccent)
                if model.mic == .processing {
                    Image(systemName: "sparkle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.keyboardOnAccent)
                        .symbolEffect(.pulse)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: Design.Size.stripMicSymbol, weight: .semibold))
                        .foregroundStyle(Color.keyboardOnAccent)
                }
            }
        }
        .frame(width: Design.Size.stripMic, height: Design.Size.stripMic)
        .animation(.linear(duration: 0.1), value: glow)
        .opacity(isEnabled ? 1 : Design.Opacity.disabledMic)
        .contentShape(Circle().inset(by: -6))
        .gesture(pressGesture)
        .onChange(of: isPressing) { _, pressing in
            if pressing { pressBegan() } else { cancelLongPress() }
        }
        .onDisappear { cancelLongPress() }
        .allowsHitTesting(isEnabled)
        .accessibilityElement()
        .accessibilityLabel(isRecording ? Strings.Voice.stop : Strings.Voice.dictate)
        .accessibilityHint(isRecording ? Strings.Voice.stopHint : Strings.Voice.dictateHint)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.tapMic() }
    }

    /// Tap → `tapMic`; held (`Design.Time.holdForRaw`) → `longPressMic` (fires while still held; the release then does nothing).
    /// A cancelled touch fires neither: `onEnded` isn't called and `isPressing` resets, cancelling the timer.
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isPressing) { _, pressing, _ in pressing = true }
            .onEnded { _ in
                cancelLongPress()
                if !longPressFired { model.tapMic() }
                longPressFired = false
            }
    }

    private func pressBegan() {
        cancelLongPress()
        longPressFired = false
        model.keyFeedback()
        pressTask = Task {
            try? await Task.sleep(for: .seconds(Design.Time.holdForRaw))
            guard !Task.isCancelled else { return }
            longPressFired = true
            model.keyFeedback()
            model.longPressMic()
        }
    }

    private func cancelLongPress() {
        pressTask?.cancel()
        pressTask = nil
    }
}

/// Raw · Light · Balanced · Polished: re-styles the last dictation in place. Used by the strip and the voice screen.
struct RestyleChips: View {
    let model: KeyboardModel
    let state: KeyboardModel.RestyleState


    private static let restyleStyles: [(KeyboardModel.DictationStyle, String)] = [
        (.raw, Strings.Level.raw), (.level(.light), Strings.Level.light), (.level(.balanced), Strings.Level.balanced),
        (.level(.polished), Strings.Level.polished),
    ]

    var body: some View {
        HStack(spacing: Design.Size.chipGap) {
            ForEach(Self.restyleStyles, id: \.1) { style, title in
                restyleChip(style, title: title, state: state)
            }
        }
    }

    private func restyleChip(_ style: KeyboardModel.DictationStyle, title: String,
                             state: KeyboardModel.RestyleState) -> some View {
        let selected = state.selected == style
        let loading = state.pending == style
        let blocked = state.pending != nil && !loading
        return Button { model.selectRestyle(style) } label: {
            ZStack {
                Text(title)
                    .font(.system(size: Design.Size.chipText, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(loading ? 0 : 1)
                if loading { ProgressView().controlSize(.mini).tint(Color.keyboardAccent) }
            }
            .foregroundStyle(selected ? Color.keyboardOnAccent : Color.keyboardAccent)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: Design.Size.chipHeight)
            .background(Capsule().fill(selected ? Color.keyboardAccent : Color.keyboardAccent.opacity(Design.Opacity.pill)))
            .frame(minHeight: Design.Size.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.pending != nil)
        .opacity(blocked ? 0.4 : 1)
        .accessibilityLabel(title)
        .accessibilityHint(selected ? Strings.Level.currentHint : Strings.Level.restyleHint)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

}

/// Recent mic levels as small vertical bars, newest on the right.
private struct LevelBars: View {
    let levels: [Float]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule()
                    .frame(width: 3, height: Self.height(levels[i]))
            }
        }
        .frame(height: 24)
        .animation(.linear(duration: 0.1), value: levels)
    }

    /// Speech RMS is small (≈0.01–0.3), so scale it up and clamp to the 3–24 pt range.
    private static func height(_ level: Float) -> CGFloat {
        let scaled = min(1, sqrt(CGFloat(max(0, level))) * 1.8)
        return 3 + scaled * 21
    }
}

/// `.plain` would dim a disabled button a second time.
private struct AsDrawn: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
