import SwiftUI

/// Top strip: dictation status and level bars on the left, the mic button on the right.
struct MicStripView: View {
    let model: KeyboardModel
    @Environment(\.colorScheme) private var scheme
    /// Resets on its own when the touch ends or is cancelled, so a cancelled hold can't fire later.
    @GestureState private var isPressing = false
    @State private var pressTask: Task<Void, Never>?
    @State private var longPressFired = false

    var body: some View {
        HStack(spacing: 10) {
            status
            Spacer(minLength: 0)
            micButton
        }
        .padding(.horizontal, 10)
    }

    // MARK: - Status

    @ViewBuilder private var status: some View {
        switch model.mic {
        case .recording(let seconds, _, let raw):
            HStack(spacing: 8) {
                LevelBars(levels: model.levels)
                Text(Self.clock(seconds))
                    .font(.footnote.monospacedDigit())
                if raw {
                    Text("Raw")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.secondary.opacity(0.25)))
                }
            }
            .foregroundStyle(KeyStyle.foreground(scheme))
        case .processing:
            chip("Processing…")
        case .needsSetup(let message), .error(let message):
            chip(message)
        case .idle:
            HStack(spacing: 8) {
                levelPill
                chip("Tap mic · hold for raw")
            }
        }
    }

    private var levelPill: some View {
        Button { model.cycleCleanupLevel() } label: {
            Text("✦ \(model.hasCustomPrompt ? "Custom" : model.cleanupLevel.title)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KeyStyle.foreground(scheme))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cleanup level: \(model.hasCustomPrompt ? "Custom" : model.cleanupLevel.title)")
        .accessibilityHint(model.hasCustomPrompt ? "Custom prompt is on" : "Double tap to switch level")
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(KeyStyle.foreground(scheme).opacity(0.7))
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

    private var micButton: some View {
        ZStack {
            Circle()
                .fill(isRecording ? Color.red : KeyStyle.characterFill(scheme))
                .shadow(color: .black.opacity(0.25), radius: 0, x: 0, y: 1)
            if model.mic == .processing {
                ProgressView()
            } else {
                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isRecording ? .white : KeyStyle.foreground(scheme))
            }
        }
        .frame(width: 38, height: 38)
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
        .accessibilityHint("Hold to dictate without cleanup")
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
