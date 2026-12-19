import SwiftUI

/// The voice screen: replaces the keys while dictating and afterwards.
///
/// ```
///  ✕               Listening · 0:07              ✦ Light
///                       ( orb )
///                  ▁▂▅▇▅▃▂▁▂▄▆▇▆▄▂▁          (re-style chips once done)
///  ⌨   space              ( ■ )               ⌫    return
/// ```
struct VoiceScreenView: View {
    let model: KeyboardModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @GestureState private var micPressing = false
    @State private var micPressTask: Task<Void, Never>?
    @State private var micLongPressFired = false
    @GestureState private var deletePressing = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .frame(height: 44)
            ZStack {
                VoiceOrb(amplitude: amplitude, phase: orbPhase, paused: !model.voiceMode || reduceMotion)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            middleRow
                .frame(height: 44)
                .padding(.horizontal, 10)
            bottomRow
                .frame(height: 72)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
        }
        .background(Color.keyboardBackground)
    }

    // MARK: - State

    private var isRecording: Bool {
        if case .recording = model.mic { true } else { false }
    }

    private var orbPhase: VoiceOrb.Phase {
        switch model.mic {
        case .recording: .listening
        case .processing: .writing
        default: .resting
        }
    }

    /// 0...1 voice strength from the last few mic levels (smoothed so the orb doesn't flicker).
    private var amplitude: CGFloat {
        guard isRecording else { return 0 }
        let recent = model.levels.suffix(3)
        let mean = recent.reduce(0, +) / Float(max(1, recent.count))
        return min(1, sqrt(CGFloat(max(0, mean))) * 1.9)
    }

    private var statusText: String {
        switch model.mic {
        case .recording(let seconds, _, let raw):
            "\(raw ? "Raw" : "Listening") · \(String(format: "%d:%02d", seconds / 60, seconds % 60))"
        case .processing: "Writing…"
        case .needsSetup(let message), .error(let message): message
        case .idle: model.restyle == nil ? "Tap to speak · hold for raw" : "Done · tap to speak again"
        }
    }

    // MARK: - Rows

    private var topBar: some View {
        HStack(spacing: 0) {
            Group {
                if model.canCancel {
                    iconButton("xmark", label: "Cancel dictation") { model.cancelDictation() }
                } else {
                    Color.clear
                }
            }
            .frame(width: 96, alignment: .leading)
            Spacer(minLength: 0)
            Text(statusText)
                .font(.system(size: 14, weight: .medium).monospacedDigit())
                .foregroundStyle(isRecording ? Color.keyboardText : Color.keyboardSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.2), value: statusText)
            Spacer(minLength: 0)
            levelPill
                .frame(width: 96, alignment: .trailing)
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder private var middleRow: some View {
        if model.mic == .idle, let state = model.restyle {
            RestyleChips(model: model, state: state)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        } else {
            MirroredWaveform(levels: model.levels, active: isRecording)
                .frame(height: 30)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }

    private var bottomRow: some View {
        let editingLocked = model.canCancel // no field edits while a dictation is in flight
        return HStack(spacing: 8) {
            iconButton("keyboard", label: "Show keyboard") { model.showKeys() }
            pillKey(Text("space"), label: "space") {
                model.keyFeedback(click: true)
                model.space()
            }
            .disabled(editingLocked)
            Spacer(minLength: 4)
            micButton
            Spacer(minLength: 4)
            deleteKey
                .disabled(editingLocked)
            pillKey(Text(model.returnLabel), label: model.returnLabel) {
                model.keyFeedback(click: true)
                model.returnKey()
            }
            .disabled(editingLocked)
        }
    }

    // MARK: - Controls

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

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.keyboardText)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.keyboardText.opacity(0.07)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func pillKey(_ title: Text, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            title
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.keyboardText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 72, height: 44)
                .background(Capsule().fill(Color.keyboardText.opacity(0.07)))
                .contentShape(Capsule())
        }
        .buttonStyle(VoiceKeyStyle())
        .accessibilityLabel(label)
    }

    /// Backspace with the keyboard's repeat (tap deletes one; hold repeats, then deletes words).
    private var deleteKey: some View {
        Image(systemName: "delete.left")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color.keyboardText)
            .frame(width: 44, height: 44)
            .background(Circle().fill(Color.keyboardText.opacity(deletePressing ? 0.16 : 0.07)))
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).updating($deletePressing) { _, pressing, _ in pressing = true })
            .onChange(of: deletePressing) { _, pressing in
                if pressing {
                    model.keyFeedback(click: true)
                    model.backspacePressBegan()
                } else {
                    model.backspacePressEnded()
                }
            }
            .accessibilityElement()
            .accessibilityLabel("delete")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.backspace() }
    }

    private var micEnabled: Bool {
        switch model.mic {
        case .needsSetup, .processing: false
        default: true
        }
    }

    private var micButton: some View {
        ZStack {
            if isRecording {
                Circle().fill(Color.keyboardAccent.opacity(0.14))
                Circle().strokeBorder(Color.keyboardAccent, lineWidth: 2)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.keyboardAccent)
                    .frame(width: 20, height: 20)
            } else {
                Circle().fill(
                    LinearGradient(colors: [VoiceOrb.champagneLight, Color.keyboardAccent, VoiceOrb.champagneDeep],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                if model.mic == .processing {
                    ProgressView().tint(Color.keyboardBackground)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.keyboardBackground)
                }
            }
        }
        .frame(width: 60, height: 60)
        .scaleEffect(micPressing ? 0.92 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: micPressing)
        .opacity(micEnabled ? 1 : 0.4)
        .contentShape(Circle().inset(by: -6))
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($micPressing) { _, pressing, _ in pressing = true }
                .onEnded { _ in
                    cancelMicLongPress()
                    if !micLongPressFired { model.tapMic() }
                    micLongPressFired = false
                }
        )
        .onChange(of: micPressing) { _, pressing in
            if pressing { micPressBegan() } else { cancelMicLongPress() }
        }
        .onDisappear { cancelMicLongPress() }
        .allowsHitTesting(micEnabled)
        .accessibilityElement()
        .accessibilityLabel(isRecording ? "Stop dictation" : "Dictate")
        .accessibilityHint("Hold to dictate without cleanup")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.tapMic() }
    }

    private func micPressBegan() {
        cancelMicLongPress()
        micLongPressFired = false
        model.keyFeedback()
        micPressTask = Task {
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            micLongPressFired = true
            model.keyFeedback()
            model.longPressMic()
        }
    }

    private func cancelMicLongPress() {
        micPressTask?.cancel()
        micPressTask = nil
    }
}

/// A gentle press-down for the voice screen's pill keys.
private struct VoiceKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The champagne orb: breathes at rest, ripples with the voice while listening, shimmers while writing.
struct VoiceOrb: View {
    enum Phase { case resting, listening, writing }

    static let champagneLight = Color(red: 0.96, green: 0.88, blue: 0.70)
    static let champagneDeep = Color(red: 0.56, green: 0.42, blue: 0.19)

    let amplitude: CGFloat
    let phase: Phase
    let paused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: paused)) { context in
            let t = paused ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                draw(in: &ctx, size: size, t: t)
            }
        }
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize, t: TimeInterval) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let maxR = min(size.width, size.height) / 2
        let a = amplitude
        let breathe = 1 + 0.035 * sin(t * (phase == .writing ? 3.2 : 1.6))
        let r = min(maxR * 0.5, 36) * (phase == .listening ? 1 + 0.22 * a : breathe)
        let accent = Color.keyboardAccent

        // Ripples: three rings drifting outward. Faster and brighter with the voice.
        if phase != .writing {
            let speed = phase == .listening ? 0.55 + 0.6 * Double(a) : 0.22
            let strength = phase == .listening ? 0.22 + 0.6 * Double(a) : 0.12
            for i in 0..<3 {
                let p = (t * speed + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let ringR = r + CGFloat(p) * (maxR - r)
                let alpha = pow(1 - p, 2) * strength
                let ring = Path(ellipseIn: CGRect(x: c.x - ringR, y: c.y - ringR, width: 2 * ringR, height: 2 * ringR))
                ctx.stroke(ring, with: .color(accent.opacity(alpha)), lineWidth: 1.5)
            }
        }

        // Glow + core.
        let core = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: accent.opacity(0.35 + 0.45 * Double(a)), radius: 12 + 18 * a))
            layer.fill(core, with: .radialGradient(
                Gradient(colors: [Self.champagneLight, accent, Self.champagneDeep]),
                center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4), startRadius: 0, endRadius: r * 1.6))
        }
        // Soft highlight.
        let hl = CGRect(x: c.x - r * 0.55, y: c.y - r * 0.62, width: r * 0.6, height: r * 0.38)
        ctx.fill(Path(ellipseIn: hl), with: .color(.white.opacity(0.28)))

        // Writing: a bright arc circling the orb.
        if phase == .writing {
            let ringR = r + 10
            var arc = Path()
            let start = Angle.radians(t * 2.6)
            arc.addArc(center: c, radius: ringR, startAngle: start, endAngle: start + .degrees(110), clockwise: false)
            ctx.stroke(arc, with: .color(accent.opacity(0.9)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            var faint = Path()
            faint.addEllipse(in: CGRect(x: c.x - ringR, y: c.y - ringR, width: 2 * ringR, height: 2 * ringR))
            ctx.stroke(faint, with: .color(accent.opacity(0.15)), lineWidth: 2.5)
        }
    }
}

/// The mic levels mirrored around the center, newest in the middle, so the wave grows outward.
private struct MirroredWaveform: View {
    let levels: [Float]
    let active: Bool

    var body: some View {
        let bars = Array(levels.reversed()) + levels
        HStack(alignment: .center, spacing: 3) {
            ForEach(bars.indices, id: \.self) { i in
                Capsule()
                    .fill(Color.keyboardAccent.opacity(active ? 0.9 : 0.25))
                    .frame(width: 3, height: active ? Self.height(bars[i]) : 3)
            }
        }
        .animation(.linear(duration: 0.1), value: levels)
        .animation(.easeOut(duration: 0.25), value: active)
    }

    private static func height(_ level: Float) -> CGFloat {
        let scaled = min(1, sqrt(CGFloat(max(0, level))) * 1.8)
        return 3 + scaled * 27
    }
}
