import SwiftUI

/// Top strip: word suggestions while typing, or dictation status, on the left; the mic button on the right.
struct MicStripView: View {
    let model: KeyboardModel
    /// Resets on its own when the touch ends or is cancelled, so a cancelled hold can't fire later.
    @GestureState private var isPressing = false
    @State private var pressTask: Task<Void, Never>?
    @State private var longPressFired = false

    var body: some View {
        HStack(spacing: 6) {
            if model.canCancel { cancelButton.transition(.opacity) }
            status
            if !model.showsSuggestions && model.restyle == nil { Spacer(minLength: 0) }
            if showsProofread {
                proofreadSlot.transition(.opacity)
            } else if showsFixTyposIcon {
                fixTyposIcon
            }
            micButton
        }
        .padding(.horizontal, 10)
        .animation(.easeOut(duration: 0.15), value: model.canCancel)
        .animation(.easeOut(duration: 0.15), value: showsProofread)
    }

    private var cancelButton: some View {
        Button { model.cancelDictation() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.keyboardSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cancel dictation")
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
                    .font(.system(size: 13).monospacedDigit())
                if raw {
                    Text("Raw")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.keyboardSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.keyboardSecondary.opacity(0.18)))
                }
            }
            .foregroundStyle(Color.keyboardText)
        case .processing:
            chip("Processing…")
        case .needsSetup(let message), .error(let message):
            chip(message)
        case .idle:
            if let state = model.restyle {
                restyleRow(state)
            } else {
                HStack(spacing: 8) {
                    levelPill
                    if !showsProofread { chip("Tap mic · hold for raw") }
                }
            }
        }
    }

    private func restyleRow(_ state: KeyboardModel.RestyleState) -> some View {
        RestyleChips(model: model, state: state)
    }

    // MARK: - Fix typos

    /// Room for words: "Fix typos" when there is text, a spinner while fixing, then Undo.
    private var showsProofread: Bool {
        model.mic == .idle && model.restyle == nil && !model.showsSuggestions
            && (model.proofread != nil || model.canProofread)
    }

    /// Otherwise it is a ✓ in the same place beside the mic, dimmed while there is nothing to fix.
    private var showsFixTyposIcon: Bool {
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
                chip("Fixing…")
            }
        case .undo:
            actionPill("Fixed · Undo", systemImage: "arrow.uturn.backward", hint: "Puts back exactly what you typed") {
                model.undoProofread()
            }
        case nil:
            actionPill("Fix typos", systemImage: "checkmark", hint: "Fixes spelling, grammar and punctuation only") {
                model.fixTypos()
            }
        }
    }

    private var fixTyposIcon: some View {
        Button { model.fixTypos() } label: {
            Image(systemName: "checkmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.keyboardAccent)
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(canFixTypos ? 1 : 0.3)
        .disabled(!canFixTypos)
        .accessibilityLabel("Fix typos")
        .accessibilityHint("Fixes spelling, grammar and punctuation only")
    }

    private var canFixTypos: Bool { model.canProofread && model.mic == .idle && model.restyle?.pending == nil }

    private func actionPill(_ title: String, systemImage: String, hint: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.titleAndIcon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.keyboardAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().strokeBorder(Color.keyboardAccent.opacity(0.5), lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    private var levelPill: some View {
        Button { model.cycleCleanupLevel() } label: {
            Text("✦ \(model.hasCustomPrompt ? "Custom" : model.cleanupLevel.title)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.keyboardAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.keyboardAccent.opacity(0.12)))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cleanup level: \(model.hasCustomPrompt ? "Custom" : model.cleanupLevel.title)")
        .accessibilityHint(model.hasCustomPrompt ? "Custom prompt is on" : "Double tap to switch level")
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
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
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.keyboardOnAccent)
                }
            }
        }
        .frame(width: 40, height: 40)
        .animation(.linear(duration: 0.1), value: glow)
        .opacity(isEnabled ? 1 : 0.4)
        .contentShape(Circle().inset(by: -6))
        .gesture(pressGesture)
        .onChange(of: isPressing) { _, pressing in
            if pressing { pressBegan() } else { cancelLongPress() }
        }
        .onDisappear { cancelLongPress() }
        .allowsHitTesting(isEnabled)
        .accessibilityElement()
        .accessibilityLabel(isRecording ? "Stop dictation" : "Dictate")
        .accessibilityHint(isRecording ? "Finishes and writes the message" : "Hold to dictate without cleanup")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.tapMic() }
    }

    /// Tap → `tapMic`; held 0.5 s → `longPressMic` (fires while still held; the release then does nothing).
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
            try? await Task.sleep(for: .seconds(0.5))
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
        (.raw, "Raw"), (.level(.light), "Light"), (.level(.balanced), "Balanced"), (.level(.polished), "Polished"),
    ]

    var body: some View {
        HStack(spacing: 4) {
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
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(loading ? 0 : 1)
                if loading { ProgressView().controlSize(.mini).tint(Color.keyboardAccent) }
            }
            .foregroundStyle(selected ? Color.keyboardOnAccent : Color.keyboardAccent)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(Capsule().fill(selected ? Color.keyboardAccent : Color.keyboardAccent.opacity(0.12)))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.pending != nil)
        .opacity(blocked ? 0.4 : 1)
        .accessibilityLabel(title)
        .accessibilityHint(selected ? "Current style" : "Rewrites the last dictation in this style")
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
