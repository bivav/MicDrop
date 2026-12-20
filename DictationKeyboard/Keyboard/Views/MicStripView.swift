import SwiftUI

/// Top strip: dictation status and level bars on the left, the mic button on the right.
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
            Spacer(minLength: 0)
            if showsProofread { proofreadSlot.transition(.opacity) }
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
                    if !showsProofread { chip("Tap mic for voice") }
                }
            }
        }
    }

    private func restyleRow(_ state: KeyboardModel.RestyleState) -> some View {
        RestyleChips(model: model, state: state)
    }

    // MARK: - Fix typos

    /// The Fix typos / Undo control sits beside the mic, on the idle strip only.
    private var showsProofread: Bool {
        model.mic == .idle && model.restyle == nil && (model.proofread != nil || model.canProofread)
    }

    /// "Fix typos" once enough has been typed by hand; a spinner while fixing; "Undo" right after a fix.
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

    private func actionPill(_ title: String, systemImage: String, hint: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.titleAndIcon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.keyboardAccentText)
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
                .foregroundStyle(Color.keyboardAccentText)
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
                // Recording: a champagne ring that glows with the voice.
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
                        .foregroundStyle(Color.keyboardBackground)
                        .symbolEffect(.pulse)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.keyboardBackground)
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
        .accessibilityLabel(isRecording ? "Stop dictation" : "Voice")
        .accessibilityHint(isRecording ? "Finishes and writes the message" : "Opens the voice screen")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.openVoice() }
    }

    /// Tap (or hold) → `openVoice`: the voice screen opens and dictation starts from there.
    /// A cancelled touch fires neither: `onEnded` isn't called and `isPressing` resets, cancelling the timer.
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isPressing) { _, pressing, _ in pressing = true }
            .onEnded { _ in
                cancelLongPress()
                if !longPressFired { model.openVoice() }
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
            model.openVoice()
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
            .foregroundStyle(selected ? Color.keyboardBackground : Color.keyboardAccentText)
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
