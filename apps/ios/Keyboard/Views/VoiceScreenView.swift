import DictationCore
import SwiftUI

/// The voice screen: replaces the keys while dictating and afterwards.
///
/// ```
///   (✕)            ✦ Light            (✓)     ✕ drops it · tap the pill to change the style · ✓ writes it
///
///    ～～～～～～ 2 · 1, then the waves ～～～～～～
///                     0:07
/// ```
/// Once written, ✕ becomes ⌨ and ✓ the mic, and the re-style chips and space / return / ⌫ appear below.
/// The wave area is a mic too: tap to dictate or finish, hold for raw.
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
                .frame(height: Design.Size.voiceTopBar)
                .padding(.top, Design.Size.voiceTopPadding) // breathing room under the keyboard's top edge
                .padding(.horizontal, Design.Size.voiceSidePadding)
            voiceArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !isBusy {
                Group {
                    middleRow
                        .frame(height: 44)
                    bottomRow
                        .frame(height: 56)
                        .padding(.bottom, 4)
                }
                .padding(.horizontal, 10)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: isBusy)
        .contentShape(Rectangle()) // see-through, like the keys: iOS's panel shows behind
    }

    // MARK: - State

    private var isRecording: Bool {
        if case .recording = model.mic { true } else { false }
    }

    /// A dictation is in flight (starting, recording or writing): only ✕, the style and ✓ are offered.
    private var isBusy: Bool { model.canCancel }

    private var wavePhase: StrandsWave.Phase {
        switch model.mic {
        case .recording: .listening
        case .processing: .writing
        default: .resting
        }
    }

    /// 0...1 voice strength from the last few mic levels, in decibels behind a noise gate: room noise
    /// (below about -40 dB) is silence, so the strands only rise for actual speech.
    private var amplitude: CGFloat {
        guard isRecording else { return 0 }
        let recent = model.levels.suffix(4)
        let mean = recent.reduce(0, +) / Float(max(1, recent.count))
        return Self.voiceStrength(rms: mean)
    }

    static let noiseGateDB: Float = -40
    static let loudDB: Float = -16

    static func voiceStrength(rms: Float) -> CGFloat {
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return CGFloat(min(1, max(0, (db - noiseGateDB) / (loudDB - noiseGateDB))))
    }

    private var statusText: String {
        switch model.mic {
        case .recording(let seconds, _, let raw):
            raw ? Strings.Voice.rawTime(time: Self.clock(seconds)) : Self.clock(seconds)
        case .processing: Strings.Voice.writing
        case .needsSetup(let message), .error(let message): message
        case .idle where isBusy: " " // the count is showing
        case .idle: model.restyle == nil ? Strings.Voice.hint : Strings.Voice.done
        }
    }

    private static func clock(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    // MARK: - Rows

    private var topBar: some View {
        HStack(spacing: 10) {
            roundButton(isBusy ? "xmark" : "keyboard", label: isBusy ? Strings.Voice.cancel : Strings.Voice.showKeyboard) {
                model.closeVoice()
            }
            Spacer(minLength: 0)
            levelPill
            Spacer(minLength: 0)
            primaryButton
        }
    }

    /// The one filled button: mic when idle, ✓ while listening, a pulsing ✦ while the AI writes.
    private var primaryButton: some View {
        let symbol = switch wavePhase {
        case .writing: "sparkle"
        case .listening: "checkmark"
        case .resting: isBusy ? "checkmark" : "mic.fill"
        }
        return Button {
            if model.mic != .processing { model.keyFeedback() }
            model.tapMic()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: Design.Size.voiceButtonSymbol, weight: .semibold))
                .symbolEffect(.pulse, isActive: wavePhase == .writing && !reduceMotion)
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(Color.keyboardOnAccent)
                .frame(width: Design.Size.voiceButton, height: Design.Size.voiceButton)
                .background(Circle().fill(Color.keyboardAccent))
                .contentShape(Circle())
        }
        .buttonStyle(VoiceKeyStyle())
        .opacity(primaryEnabled ? 1 : wavePhase == .writing ? 0.85 : 0.35)
        .allowsHitTesting(primaryEnabled)
        .animation(.easeOut(duration: 0.2), value: primaryEnabled)
        .accessibilityLabel(isBusy ? Strings.Voice.finish : Strings.Voice.dictate)
        .accessibilityHint(isBusy ? Strings.Voice.finishHint : Strings.Voice.startHint)
    }

    private var primaryEnabled: Bool { micEnabled && model.countdown == nil }

    @ViewBuilder private var middleRow: some View {
        if model.mic == .idle, let state = model.restyle {
            RestyleChips(model: model, state: state)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        } else {
            Color.clear
        }
    }

    /// space (wide) · return · ⌫ at the far right, like the keyboard's backspace corner.
    private var bottomRow: some View {
        HStack(spacing: 8) {
            pillKey(Text(Strings.Key.space), label: Strings.Key.space, width: nil) {
                model.keyFeedback(click: true)
                model.space()
            }
            pillKey(Text(model.returnLabel), label: model.returnLabel, width: Design.Size.voiceReturnWidth) {
                model.keyFeedback(click: true)
                model.returnKey()
            }
            deleteKey
        }
    }

    // MARK: - Controls

    /// The cleanup style; it can still be changed while talking (it is read when the dictation ends).
    private var levelPill: some View {
        Button { model.cycleCleanupLevel() } label: {
            Text(Strings.Level.pill(level: levelTitle))
                .font(.system(size: Design.Size.voicePillText, weight: .medium))
                .foregroundStyle(Color.keyboardText)
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(height: Design.Size.voicePill)
                .background(Capsule().fill(Color.keyboardKey.opacity(Design.Opacity.voicePill)))
                .contentShape(Capsule())
        }
        .buttonStyle(VoiceKeyStyle())
        .opacity(wavePhase == .writing ? 0.5 : 1)
        .disabled(wavePhase == .writing || isRaw)
        .accessibilityLabel(Strings.Level.spoken(level: levelTitle))
        .accessibilityHint(model.hasCustomPrompt ? Strings.Level.customHint : Strings.Level.switchHint)
    }

    private var isRaw: Bool {
        if case .recording(_, _, true) = model.mic { true } else { false }
    }

    private var levelTitle: String {
        isRaw ? Strings.Level.raw : model.hasCustomPrompt ? Strings.Level.custom : model.cleanupLevel.title
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(Color.keyboardText)
                .frame(width: Design.Size.voiceButton, height: Design.Size.voiceButton)
                .background(Circle().fill(Color.keyboardKey))
                .contentShape(Circle())
        }
        .buttonStyle(VoiceKeyStyle())
        .accessibilityLabel(label)
    }

    private func pillKey(_ title: Text, label: String, width: CGFloat? = 72,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            title
                .font(.system(size: Design.Size.voiceKeyText, weight: .medium))
                .foregroundStyle(Color.keyboardText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: width, height: Design.Size.voiceKey)
                .frame(maxWidth: width == nil ? .infinity : nil)
                .background(Capsule().fill(Color.keyboardKey))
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
            .frame(width: Design.Size.voiceKey, height: Design.Size.voiceKey)
            .background(Circle().fill(Color.keyboardKey))
            .opacity(deletePressing ? 0.6 : 1)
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
            .accessibilityLabel(Strings.Key.delete)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.backspace() }
    }

    private var micEnabled: Bool {
        switch model.mic {
        case .needsSetup, .processing: false
        default: true
        }
    }

    /// The count, then the waves, with the time (or a hint) below. The whole area is a mic: tap to dictate, tap
    /// again to finish; hold for a raw dictation.
    private var voiceArea: some View {
        VStack(spacing: 2) {
            ZStack {
                StrandsWave(voice: amplitude, phase: wavePhase, paused: !model.voiceMode || reduceMotion)
                    .frame(maxWidth: .infinity, maxHeight: Design.Size.voiceWave)
                    .opacity(model.countdown == nil ? 1 : 0)
                if let count = model.countdown {
                    Text("\(count)")
                        .font(.system(size: Design.Size.voiceCount, weight: .thin, design: .rounded))
                        .foregroundStyle(Color.keyboardText)
                        .id(count)
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .scale(scale: 1.35).combined(with: .opacity),
                            removal: .scale(scale: 0.7).combined(with: .opacity)))
                        .accessibilityHidden(true)
                }
            }
            .frame(maxHeight: .infinity)
            .animation(.easeOut(duration: 0.22), value: model.countdown)
            Text(statusText)
                .font(.system(size: Design.Size.voiceStatusText, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.keyboardSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.2), value: statusText)
                .padding(.horizontal, 14)
                .padding(.bottom, isBusy ? 22 : 2)
        }
        .contentShape(Rectangle())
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
        .accessibilityLabel(isRecording ? Strings.Voice.stop : Strings.Voice.dictate)
        .accessibilityHint(isRecording ? Strings.Voice.stopHint : Strings.Voice.dictateHint)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.tapMic() }
    }

    private func micPressBegan() {
        cancelMicLongPress()
        micLongPressFired = false
        model.keyFeedback()
        micPressTask = Task {
            try? await Task.sleep(for: .seconds(Design.Time.holdForRaw))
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

/// Hairline strands of light rolling across the voice screen like slow sea swells. They roll gently while
/// waiting; while listening the voice raises the swells, slowly, the way the sea gets rougher (it never
/// shakes them); while writing they calm and a glint of light travels along them. Back strands are smaller,
/// dimmer and slower, for depth. A faint light blooms behind the centre as you speak.
struct StrandsWave: View {
    enum Phase { case resting, listening, writing }

    /// 0...1 voice strength.
    let voice: CGFloat
    let phase: Phase
    let paused: Bool

    @Environment(\.colorScheme) private var colorScheme
    /// Smoothed per-frame values (a reference type, so drawing can update it without re-rendering).
    @State private var motion = Motion()

    private struct Strand {
        let amplitude: CGFloat // share of the full swing
        let frequency: Double // waves across the width
        let speed: Double // phase drift, radians per second
        let offset: Double
        let width: CGFloat
        let opacity: Double
        let response: CGFloat // how fast it follows the voice
        let tint: Int // index into the palette
    }

    private static let strands: [Strand] = [
        // Swells travelling one way at a steady pace: a crest takes 4–6.5 s to cross the screen
        // (speed = 2π · frequency / seconds per crossing).
        Strand(amplitude: 1.0, frequency: 1.4, speed: 2.2, offset: 0.4, width: 1.5, opacity: 0.95, response: 3.6, tint: 0),
        Strand(amplitude: 0.8, frequency: 1.7, speed: 2.09, offset: 1.7, width: 1.1, opacity: 0.7, response: 3.0, tint: 1),
        Strand(amplitude: 0.65, frequency: 1.1, speed: 1.1, offset: 3.0, width: 1.0, opacity: 0.55, response: 2.6, tint: 2),
        Strand(amplitude: 0.5, frequency: 2.0, speed: 2.75, offset: 4.4, width: 0.9, opacity: 0.45, response: 2.2, tint: 3),
    ]

    final class Motion {
        var amps: [CGFloat] = Array(repeating: 0.06, count: 4)
        var voice: CGFloat = 0
        var writing: CGFloat = 0
        var last: TimeInterval = 0
        var phases: [Double] = Array(repeating: 0, count: 4)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: paused)) { context in
            Canvas { ctx, size in
                #if PICTURES
                hold(at: 2)
                draw(in: &ctx, size: size, t: 2)
                #else
                draw(in: &ctx, size: size, t: context.date.timeIntervalSinceReferenceDate)
                #endif
            }
        }
        .accessibilityHidden(true)
    }

    #if PICTURES
    /// The wave as it looks `t` seconds in, with every easing finished, however often it is drawn.
    private func hold(at t: TimeInterval) {
        motion.last = t
        motion.voice = phase == .listening ? voice : 0
        motion.writing = phase == .writing ? 1 : 0
        motion.phases = Self.strands.map { $0.speed * t }
        let height: CGFloat = switch phase {
        case .resting: 0.14
        case .listening: 0.16 + 0.84 * voice
        case .writing: 0.1
        }
        motion.amps = Self.strands.map { _ in height }
    }
    #endif

    private var palette: [Color] {
        colorScheme == .dark
            ? [.white, Color(white: 0.84), Color(white: 0.68), Color(white: 0.55)]
            : [Color(white: 0.07), Color(white: 0.24), Color(white: 0.38), Color(white: 0.5)]
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize, t: TimeInterval) {
        guard size.width > 1, size.height > 1 else { return }
        // Ease every value toward its target, frame by frame.
        let m = motion
        let dt = CGFloat(m.last == 0 || paused ? 1 : min(0.05, max(0, t - m.last)))
        m.last = t
        func ease(_ value: CGFloat, to target: CGFloat, rate: CGFloat) -> CGFloat {
            value + (target - value) * (1 - exp(-dt * rate))
        }
        // Like a level meter: rises promptly with the voice, settles slowly, so it follows speech without flicker.
        let voiceTarget = phase == .listening ? voice : 0
        m.voice = ease(m.voice, to: voiceTarget, rate: voiceTarget > m.voice ? 9 : 2.3)
        m.writing = ease(m.writing, to: phase == .writing ? 1 : 0, rate: 4)
        let target: CGFloat = switch phase {
        case .resting: 0.14
        case .listening: 0.16 + 0.84 * m.voice // silent: calm, gentle swells
        case .writing: 0.1
        }
        let pace = 1 + 1.0 * Double(m.voice)
        for i in m.phases.indices { m.phases[i] += Double(dt) * Self.strands[i].speed * pace }
        for i in m.amps.indices {
            let rate = Self.strands[i].response * (target > m.amps[i] ? 2.0 : 0.9)
            m.amps[i] = ease(m.amps[i], to: target, rate: rate)
        }

        let w = size.width, h = size.height, mid = h / 2
        let swing = h * 0.40
        let dark = colorScheme == .dark
        let colors = palette

        // Soft bloom behind the centre, brighter with the voice.
        let bloom = 0.05 + 0.22 * Double(m.voice) + 0.06 * Double(m.writing)
        // A circle squashed into a wide oval, fading fully to clear at its rim (no visible edge).
        var glowCtx = ctx
        glowCtx.translateBy(x: w / 2, y: mid)
        glowCtx.scaleBy(x: 1, y: min(1, h * 0.5 / (w * 0.34)))
        let r = w * 0.34
        glowCtx.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
                     with: .radialGradient(Gradient(stops: [
                         .init(color: colors[1].opacity(bloom * (dark ? 0.7 : 0.25)), location: 0),
                         .init(color: colors[1].opacity(bloom * 0.35 * (dark ? 0.7 : 0.25)), location: 0.55),
                         .init(color: colors[1].opacity(0), location: 1),
                     ]), center: .zero, startRadius: 0, endRadius: r))

        var paths: [Path] = []
        for (i, s) in Self.strands.enumerated() {
            var path = Path()
            let amp = swing * s.amplitude * m.amps[i]
            // A steady roll that quickens a little while you talk (accumulated, so a speed change never jumps).
            let drift = m.phases[i] + s.offset
            var x: CGFloat = 0
            while x <= w {
                let u = Double(x / w)
                // Tallest in the middle, but the swells keep rolling right to the (faded) edges: not pinned
                // like a plucked string.
                let envelope = 0.35 + 0.65 * pow(sin(Double.pi * u), 1.2)
                // A very slow change in height along each swell keeps it organic, not mechanical.
                let swell = 0.8 + 0.2 * sin(2 * .pi * 0.5 * u - t * 0.25 + s.offset * 2)
                let wave = sin(2 * .pi * s.frequency * u - drift) // minus: the swells roll left to right
                let y = mid - amp * CGFloat(envelope * swell * wave)
                if x == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                x += 2.5
            }
            paths.append(path)
        }

        func fade(_ color: Color, _ opacity: Double) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: [
                .init(color: color.opacity(0), location: 0.02),
                .init(color: color.opacity(opacity * 0.25), location: 0.16),
                .init(color: color.opacity(opacity), location: 0.36),
                .init(color: color.opacity(opacity), location: 0.64),
                .init(color: color.opacity(opacity * 0.25), location: 0.84),
                .init(color: color.opacity(0), location: 0.98),
            ]), startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
        }

        // Soft glow under the strands.
        ctx.drawLayer { glow in
            glow.addFilter(.blur(radius: 4))
            for (i, s) in Self.strands.enumerated() {
                glow.stroke(paths[i], with: fade(colors[s.tint], s.opacity * (dark ? 0.55 : 0.25)),
                            style: StrokeStyle(lineWidth: s.width * 3.5, lineCap: .round))
            }
        }
        // The hairlines themselves, the brightest on top.
        for (i, s) in Self.strands.enumerated().reversed() {
            ctx.stroke(paths[i], with: fade(colors[s.tint], s.opacity),
                       style: StrokeStyle(lineWidth: s.width, lineCap: .round, lineJoin: .round))
        }

        // Writing: little stars twinkle along the brightest strand (the AI at work), and a glint travels it.
        if m.writing > 0.01 {
            func strandY(_ x: CGFloat) -> CGFloat {
                let s = Self.strands[0]
                let u = Double(x / w)
                let envelope = 0.35 + 0.65 * pow(sin(Double.pi * u), 1.2)
                let swell = 0.8 + 0.2 * sin(2 * .pi * 0.5 * u - t * 0.25 + s.offset * 2)
                return mid - swing * s.amplitude * m.amps[0] * CGFloat(envelope * swell * sin(2 * .pi * s.frequency * u - (m.phases[0] + s.offset)))
            }
            func hash(_ n: Double) -> Double { let v = sin(n * 12.9898) * 43758.5453; return v - v.rounded(.down) }
            func star(at c: CGPoint, radius r: CGFloat) -> Path {
                var p = Path()
                let k = r * 0.26
                p.move(to: CGPoint(x: c.x, y: c.y - r))
                p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
                p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + k, y: c.y + k))
                p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
                p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - k, y: c.y - k))
                return p
            }
            let starColor = colors[0]
            for k in 0..<4 {
                // Each star twinkles in and out over ~1.6 s, then reappears somewhere new along the strand.
                let cycle = t / 1.6 + Double(k) / 4
                let n = cycle.rounded(.down)
                let life = cycle - n
                let twinkle = pow(sin(Double.pi * life), 2)
                let x = w * CGFloat(0.2 + 0.6 * hash(n * 7 + Double(k)))
                let lift = CGFloat(-6 - 10 * hash(n * 3 + Double(k) + 0.5))
                let c = CGPoint(x: x, y: strandY(x) + lift)
                let r = CGFloat(2.5 + 4.5 * twinkle) * (k == 0 ? 1.25 : 1)
                let alpha = twinkle * Double(m.writing)
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: 3))
                    glow.fill(star(at: c, radius: r * 1.5), with: .color(starColor.opacity(alpha * 0.6)))
                }
                ctx.fill(star(at: c, radius: r), with: .color(starColor.opacity(alpha)))
            }

            let p = (t * 0.35).truncatingRemainder(dividingBy: 1) * 1.3 - 0.15
            let glint = Color.white.opacity(0.9 * Double(m.writing) * (dark ? 1 : 0.6))
            // The gradient spans just the glint (clear beyond it), so it never lights the whole strand.
            ctx.stroke(paths[0], with: .linearGradient(Gradient(colors: [.clear, glint, .clear]),
                                                       startPoint: CGPoint(x: w * CGFloat(p - 0.1), y: 0),
                                                       endPoint: CGPoint(x: w * CGFloat(p + 0.1), y: 0)),
            style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}
