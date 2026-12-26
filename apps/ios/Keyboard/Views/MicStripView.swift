import DictationCore
import SwiftUI

/// The bar above the keys: the style (or word suggestions while typing) on the left, which opens into the row for what was
/// said or typed and takes the place of Fix and the star; the three dots and the mic, always last, on the right. The keys and the style stay there while it
/// listens: only the mic grows, to have room for the wave, with ✕ beside it. Over the clipboard panel: the way back, its
/// name, the bin and the mic.
///
/// The controls are Liquid Glass, the keys are not. Every round button is 44 wide around a circle of 40, so the first
/// and last of them end where the first and last key do. Nothing is swapped for something else: glass moves and changes
/// its shape, and what is on it moves along.
struct MicStripView: View {
    let model: KeyboardModel
    /// Of the wave. `MochiStage` moves it on.
    let motion: WaveMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 393 // not in shared/design: until the real width is known

    var body: some View {
        HStack(spacing: Self.gap) {
            left
            right
            MicButton(model: model, motion: motion)
        }
        .overlay {
            GeometryReader { bar in
                StyleSwitch(model: model, form: form, star: starHome(in: bar.size.width))
                star(in: bar.size.width)
            }
        }
        .padding(.horizontal, KeyboardTheme.sideMargin - Self.air)
        .offset(y: KeyboardTheme.stripTop - Self.air)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(.glass(isStill: reduceMotion), value: look)
    }

    /// Around everything in the bar, so all of it is 8 apart.
    static let air: CGFloat = 2 // not in shared/design: only the iPhone has it
    static let gap: CGFloat = 4 // not in shared/design: only the iPhone has it

    // MARK: - What it shows

    private enum Left { case style, suggestions, message, clipboard }

    /// What moves the glass when it changes.
    private struct Look: Equatable {
        var left: Left, isOpen: Bool, dots: Bool, star: RowStar.Place, cancel: Bool
    }

    private var look: Look {
        Look(left: shown, isOpen: isOpen, dots: showsDots, star: starPlace, cancel: model.canCancel)
    }

    private var shown: Left {
        if model.canCancel { .style } else if isInClipboard { .clipboard } else if model.showsSuggestions { .suggestions }
        else if message != nil { .message } else { .style }
    }

    /// Also behind `ClipEditorView`, which goes back to it.
    private var isInClipboard: Bool { model.mode == .clipboard || model.mode == .clipEdit }

    /// The row for what was said or typed.
    private var isOpen: Bool { shown == .style && !model.canCancel && model.restyle != nil }

    private var form: StyleSwitch.Form {
        switch shown {
        case .style: isOpen ? .row : .pill
        case .clipboard: .back
        case .suggestions, .message: .none
        }
    }

    /// `StyleSwitch` lies over it.
    @ViewBuilder private var left: some View {
        switch shown {
        case .style:
            Spacer(minLength: 0)
        case .suggestions:
            SuggestionBar(model: model).frame(height: Design.Size.touchTarget).transition(under)
        case .message:
            MessageText(message ?? "").transition(under)
            Spacer(minLength: 0)
        case .clipboard:
            clipboard
        }
    }

    /// Words without glass: the row rolls over them.
    private var under: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.07)), removal: .opacity.animation(.easeOut(duration: 0.14)))
    }

    @ViewBuilder private var right: some View {
        if model.canCancel {
            GlassButton(label: Strings.Voice.cancel) { model.cancelDictation() } icon: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)) // not in shared/design: the size of a symbol in its button
            }
            .transition(.glass(from: .trailing, isStill: reduceMotion))
        } else if shown == .clipboard {
            bin.transition(.glass(from: .trailing, isStill: reduceMotion))
        } else {
            if starPlace == .bar {
                fix.transition(.glass(from: .trailing, isStill: reduceMotion))
                Color.clear.frame(width: Design.Size.touchTarget, height: Design.Size.touchTarget)
            }
            if showsDots { dots.transition(.glass(from: .trailing, isStill: reduceMotion)) }
        }
    }

    @ViewBuilder private var clipboard: some View {
        Color.clear.frame(width: Design.Size.touchTarget, height: Design.Size.touchTarget) // the way back: `StyleSwitch`
        Group {
            if let message {
                MessageText(message)
            } else {
                Text(Strings.Clipboard.title)
                    .font(.system(size: Design.Size.suggestionText, weight: .semibold))
                    .foregroundStyle(Color.keyboardText)
                    .padding(.leading, 4) // not in shared/design: only the iPhone has it
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .transition(.glass(from: .leading, isStill: reduceMotion))
        Spacer(minLength: 0)
    }

    /// It asks in iOS's own menu, which grows out of it: a keyboard can't show an alert.
    private var bin: some View {
        Menu {
            Section(Strings.Clipboard.clearQuestion) {
                Button(Strings.Clipboard.clear, systemImage: "trash", role: .destructive) {
                    model.keyFeedback(click: true)
                    model.clips.clear()
                }
                .tint(.red) // not in shared/design: as iOS shows it, the picture too
            }
        } label: {
            Image(systemName: "trash").font(.system(size: 16, weight: .medium)).glassCircle(isOn: model.clips.canClear) // not in shared/design: the size of a symbol in its button
        }
        .menuStyle(.button)
        .buttonStyle(AsDrawn())
        .disabled(!model.clips.canClear)
        .accessibilityLabel(Strings.Clipboard.clear)
    }

    // MARK: - Fix

    /// Left of the star, and with it: over the row there is no room for either. Light runs along the word while it corrects.
    private var fix: some View {
        GlassButton(label: model.isFixing ? Strings.Strip.fixing : Strings.Strip.fixSpoken, hint: Strings.Strip.fixHint,
                    isOn: model.canProofread && model.mic == .idle) { model.fixTypos() } icon: {
            Text(Strings.Strip.fix)
                .font(.system(size: Design.Size.stripButtonText, weight: .semibold))
                .fixedSize()
                .runningLight(isOn: model.isFixing)
        }
    }

    // MARK: - The three dots

    /// Also while something went wrong, so that nothing else moves. Beside the row and the mic there is no room for them on a
    /// small iPhone with a larger display.
    private var showsDots: Bool {
        guard model.offersMenu || model.hasClipboard && hasError && shown == .message else { return false }
        guard isOpen else { return true }
        let inside = width - 2 * (KeyboardTheme.sideMargin - Self.air)
        return StyleSwitch.width(of: model.restyle) + 2 * Self.air + 2 * (Design.Size.touchTarget + Self.gap) <= inside
    }

    /// `BarMenu` is in their place while it is open.
    private var dots: some View {
        GlassButton(label: Strings.Strip.more, isOn: model.offersMenu && !model.isWriting) { model.openMenu() } icon: {
            HStack(spacing: BarMenu.dotGap - BarMenu.dot) {
                ForEach(0..<3) { _ in Circle().frame(width: BarMenu.dot, height: BarMenu.dot) }
            }
        }
        .opacity(model.showsMenu ? 0 : 1)
        .animation(nil, value: model.showsMenu)
    }

    /// What is missing, or what went wrong.
    private var message: String? {
        switch model.mic {
        case .needsSetup(let text), .error(let text): text
        case .idle, .recording, .processing: nil
        }
    }

    private var hasError: Bool {
        if case .error = model.mic { true } else { false }
    }

    // MARK: - The star

    /// Before the dots. The row takes its place.
    private var starPlace: RowStar.Place {
        if isOpen { return .row }
        if model.canCancel || isInClipboard { return .away }
        if case .needsSetup = model.mic, !model.showsSuggestions { return .away }
        return .bar
    }

    /// The middle of it.
    private func starHome(in width: CGFloat) -> CGFloat {
        width - Design.Size.touchTarget / 2 - (model.offersMenu || showsDots ? 2 : 1) * (Design.Size.touchTarget + Self.gap)
    }

    private func star(in width: CGFloat) -> some View {
        RowStar(model: model, place: starPlace)
            .position(x: starPlace == .away ? width - 1.5 * Design.Size.touchTarget + 20 : starHome(in: width), // into the mic
                      y: Design.Size.touchTarget / 2)
    }
}

/// One line from the keyboard, where the level is otherwise.
private struct MessageText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: Design.Size.stripText))
            .foregroundStyle(Color.keyboardSecondary)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .padding(.leading, 6) // not in shared/design: only the iPhone has it
    }
}

/// Tap → `tapMic`; held (`Design.Time.holdForRaw`) → `longPressMic`, which fires while still held; the release then does nothing.
/// While it listens it is wide, with the wave beside a pink mic, and a tap finishes. Then Mochi drops from here
/// (`MochiStage`), three dots move while it writes, and the mic comes back.
private struct MicButton: View {
    /// While a dictation runs.
    private static let wide: CGFloat = 112 // not in shared/design: only the iPhone has it
    let model: KeyboardModel
    let motion: WaveMotion
    /// Resets on its own when the touch ends or is cancelled, so a cancelled hold can't fire later.
    @GestureState private var isPressing = false
    @State private var pressTask: Task<Void, Never>?
    @State private var longPressFired = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .frame(width: model.canCancel ? Self.wide : Design.Size.stripMic, height: Design.Size.stripMic)
            .overlay(alignment: .leading) { beside.frame(width: 66, height: 28).padding(.leading, 10) } // not in shared/design: the size of the Mac's wave
            .overlay(alignment: .trailing) { sign.frame(width: Design.Size.stripMic, height: Design.Size.stripMic) }
            .barGlass(.capsule)
            .padding(.horizontal, MicStripView.air)
            .frame(height: Design.Size.touchTarget)
            .contentShape(Rectangle())
            .givesIn(isPressing)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isPressing) { _, pressing, _ in pressing = true }
                .onEnded { _ in
                    cancelLongPress()
                    if !longPressFired { model.tapMic() }
                    longPressFired = false
                })
            .onChange(of: isPressing) { _, pressing in
                if pressing { pressBegan() } else { cancelLongPress() }
            }
            .onDisappear { cancelLongPress() }
            .allowsHitTesting(isEnabled)
            .accessibilityElement()
            .accessibilityLabel(model.isListening ? Strings.Voice.finish : model.mic == .processing ? Strings.Voice.writing : Strings.Voice.dictate)
            .accessibilityHint(model.isListening ? Strings.Voice.finishHint : model.mic == .processing ? "" : Strings.Voice.dictateHint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.tapMic() }
    }

    private var sign: some View {
        Image(systemName: "mic")
            .font(.system(size: 16, weight: .semibold)) // not in shared/design: the size of a symbol in its button
            .foregroundStyle(model.isListening ? Design.Color.silkDeep.color : .keyboardText)
            .opacity(model.showsMochi ? 0 : isEnabled ? 1 : Design.Opacity.disabledMic)
            .scaleEffect(model.showsMochi ? 0.3 : 1)
            .animation(model.showsMochi ? .easeOut(duration: 0.08) : .spring(duration: 0.32, bounce: 0.4), value: model.showsMochi)
    }

    /// Nothing while the microphone starts: nothing says that it listens before it does.
    private var beside: some View {
        ZStack {
            if model.isListening {
                SilkWave(motion: motion, isStill: reduceMotion)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.1)),
                                            removal: .opacity.animation(.easeOut(duration: 0.3).delay(reduceMotion ? 0 : 0.1))))
            } else if model.mic == .processing {
                WritingDots(isStill: reduceMotion)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.45)),
                                            removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
        }
    }

    private var isEnabled: Bool {
        switch model.mic {
        case .needsSetup, .processing: false
        default: !model.isStarting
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
