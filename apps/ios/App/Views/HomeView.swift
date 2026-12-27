import DictationCore
import SwiftUI

/// Mochi on its stage. Until everything is set up, the four steps float around it, and the next one is below. After that: how
/// MicDrop writes, shown on one sentence, and a field to try it. What floats has depth when the phone is turned (`Tilt`).
struct HomeView: View {
    enum Step: Int, CaseIterable { case keyboard, microphone, key, say }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilt = Tilt()
    @State private var isThere = false
    @State private var style = AppSettings.current.style
    @State private var words = ""
    @State private var asksForKey = false
    @State private var place = ScrollPosition(edge: .top)
    @State private var isTouched = false
    @FocusState private var isWriting: Bool

    private var step: Step? { model.nextStep }
    /// The keyboard takes half of the screen. Mochi is small then and the example is away, so the field is in view.
    private var isTrying: Bool { isWriting && step == nil }

    var body: some View {
        GeometryReader { screen in
            // Mochi gets what is left on a small iPhone
            let air = isTrying ? min(max(screen.size.height - 290, 60), 140) : min(max(screen.size.height * 0.54, 210), 400), size = air * 0.172
            ScrollView {
                VStack(spacing: 0) {
                    WordStage(style: style, air: air, size: size, middle: air * 0.41, isShown: step == nil && !isTrying, isAlone: isTrying) {
                        MochiFriend(size: size, words: step == nil ? style.rawValue : "", seconds: Self.seconds(style)).depth(12)
                    }
                    .background { Spotlight(size: size, middle: air * 0.41, floor: air * 0.41 + size * 3.05) }
                    .overlay(alignment: .top) { orbs(size: size, middle: air * 0.41) }
                    .overlay(alignment: .bottom) { if let step { explanation(step) } }
                    controls.padding(.top, 22)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .frame(minHeight: screen.size.height, alignment: .center)
                .contentShape(Rectangle())
                .onTapGesture { isWriting = false } // anywhere beside the field
            }
            .scrollBounceBehavior(isWriting ? .always : .basedOnSize)
            .scrollDismissesKeyboard(.immediately)
            .scrollPosition($place)
            .onScrollPhaseChange { _, phase in isTouched = phase == .tracking || phase == .interacting || phase == .decelerating }
            // iOS first announces a keyboard that is too tall, pushes the page up for it and leaves it there
            .onScrollGeometryChange(for: Bool.self) { page in
                page.contentOffset.y + page.contentInsets.top > max(page.contentSize.height - page.containerSize.height, 0) + 1
            } action: { _, isTooFar in
                if isTooFar, !isTouched { place.scrollTo(edge: .bottom) }
            }
            .scrollIndicators(.hidden)
        }
        .background { StageLight() }
        .environment(tilt)
        .animation(.app, value: step)
        .animation(.app, value: isTrying)
        .asksForKey($asksForKey, model)
        .onAppear { (style, isThere) = (AppSettings.current.style, true) }
        .onDisappear { isThere = false }
        .onChange(of: scenePhase) { _, phase in if phase == .active { style = AppSettings.current.style } }
        .onChange(of: style) {
            guard style != AppSettings.current.style else { return }
            AppSettings.save(style)
            isWriting = false // the keyboard reads it when it opens
        }
        .onChange(of: isWriting) { if !isWriting { style = AppSettings.current.style } } // the pill on the keyboard changes it too
        .onChange(of: isThere && scenePhase == .active && !reduceMotion, initial: true) { _, moves in if moves { tilt.start() } else { tilt.stop() } }
        .task(id: step) { await noticeTheKeyboard() }
    }

    // MARK: - How it writes

    @ViewBuilder private var controls: some View {
        VStack(spacing: 14) {
            if step == nil {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.interpolate)
                    .animation(.app, value: style)
                Picker(Strings.Home.stylePicker, selection: $style) {
                    ForEach(WritingStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .sensoryFeedback(.selection, trigger: style)
            }
            if step == nil || step == .say { field }
            button
            if let step, step != .key { // that one says it itself
                Text(Strings.Setup.privacy).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(step == nil ? Sentence.written(style) : "")
    }

    /// How long Mochi says it.
    private static func seconds(_ style: WritingStyle) -> Double {
        switch style {
        case .raw: 1.9
        case .balanced: 1.6
        case .polish: 1.1
        }
    }

    private var summary: String {
        switch style {
        case .raw: Strings.Settings.rawSummary
        case .balanced: Strings.Settings.balancedSummary
        case .polish: Strings.Settings.polishSummary
        }
    }

    private var field: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField(Strings.Home.tryField, text: $words, axis: .vertical)
                    .lineLimit(1...4)
                    .multilineTextAlignment(.leading)
                    .focused($isWriting)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 15)
                    .contentShape(Rectangle())
                    .onTapGesture { isWriting = true }
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26, style: .continuous))
                if isWriting {
                    Button { isWriting = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down").frame(width: 52, height: 52).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel(Strings.Home.hideKeyboard)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            if isWriting, words.isEmpty, step == nil {
                Text(Strings.Home.tryHint).font(.footnote).foregroundStyle(.secondary)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.app, value: isWriting)
    }

    // MARK: - Setup

    /// The steps, floating around Mochi: done, next, and still to come.
    private func orbs(size: CGFloat, middle: CGFloat) -> some View {
        GeometryReader { space in
            ForEach(Step.allCases, id: \.self) { one in
                let place = Self.places[one.rawValue], isNext = one == step, done = isDone(one)
                Image(systemName: done ? "checkmark" : symbol(one))
                    .font(.system(size: 19, weight: .semibold)) // not in shared/design: the size of a symbol in its button
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(isNext ? AnyShapeStyle(AppTheme.onAccent) : done ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)) // not in shared/design: as iOS shows it
                    .frame(width: 52, height: 52)
                    .glassEffect(isNext ? .regular.tint(AppTheme.accent) : .regular, in: .circle)
                    .scaleEffect(step == nil ? 0.2 : isNext ? 1.18 : done ? 0.86 : 1)
                    .opacity(step == nil ? 0 : 1)
                    .floating(reduceMotion || step == nil ? 0 : 5, seconds: 4.6 + Double(one.rawValue) * 0.5, from: Double(one.rawValue) * 1.7)
                    .depth(place.depth)
                    .position(x: space.size.width / 2 - 0.4 * size + (step == nil ? 0 : place.x * size), y: middle + (step == nil ? 0 : place.y * size))
                    .accessibilityElement()
                    .accessibilityLabel(title(one))
                    .accessibilityValue(done ? Strings.Setup.stepDone : "")
                    .accessibilityHidden(step == nil)
            }
        }
        .animation(.spring(duration: 0.6, bounce: 0.25), value: step)
        .allowsHitTesting(false)
    }

    private static let places: [(x: CGFloat, y: CGFloat, depth: CGFloat)] = [(-2.0, -0.75, 24), (1.95, -0.85, 14), (2.5, 0.75, 30), (-1.75, 1.35, 18)]

    private func explanation(_ step: Step) -> some View {
        VStack(spacing: 10) {
            Text(title(step)).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(text(step)).foregroundStyle(.secondary).contentTransition(.interpolate)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .id(step)
        .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: 60).combined(with: .opacity), removal: .offset(x: -60).combined(with: .opacity)))
        .depth(5)
    }

    private func isDone(_ step: Step) -> Bool {
        switch step {
        case .keyboard: model.keyboardEnabled
        case .microphone: model.micGranted
        case .key: model.keyWorks
        case .say: model.fullAccess
        }
    }

    private func symbol(_ step: Step) -> String {
        switch step {
        case .keyboard: "keyboard"
        case .microphone: "microphone"
        case .key: "key"
        case .say: "waveform"
        }
    }

    private func title(_ step: Step) -> String {
        switch step {
        case .keyboard: Strings.Setup.keyboardTitle
        case .microphone: Strings.Setup.microphone
        case .key: Strings.Setup.keyTitle
        case .say: Strings.Setup.sayTitle
        }
    }

    private func text(_ step: Step) -> String {
        switch step {
        case .keyboard: Strings.Setup.keyboardText
        case .microphone: model.micDenied ? Strings.Setup.microphoneOffText : Strings.Setup.microphoneText
        case .key: model.isCheckingKey ? Strings.KeyEntry.checking : model.keyMessage ?? Strings.Setup.keyText
        case .say: Strings.Setup.sayText
        }
    }

    /// What the next step needs.
    @ViewBuilder private var button: some View {
        Group {
            switch step {
            case .keyboard: Button(Strings.Setup.openSettings, action: openSettings).mainButton()
            case .microphone:
                Button(model.micDenied ? Strings.Setup.openSettings : Strings.Setup.microphone) {
                    if model.micDenied { openSettings() } else { Task { await model.requestMic() } }
                }
                .mainButton()
            case .key: Button(Strings.Setup.addKey) { asksForKey = true }.mainButton().disabled(model.isCheckingKey)
            case .say:
                if !isWriting { Button(Strings.Setup.fullAccess, action: openSettings).buttonStyle(.glass).controlSize(.large) }
            case nil: EmptyView()
            }
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    /// Only the keyboard itself can tell that it has Full Access, once it is open.
    private func noticeTheKeyboard() async {
        guard step == .say else { return }
        while !Task.isCancelled, !model.fullAccess {
            try? await Task.sleep(for: .seconds(1))
            model.refresh()
        }
    }
}

extension AppSettings {
    static var current: AppSettings { UserDefaults.appGroup.map(load(from:)) ?? AppSettings() }

    /// Only the style: the keyboard or Settings may have changed the rest.
    static func save(_ style: WritingStyle) {
        guard let defaults = UserDefaults.appGroup else { return }
        var stored = load(from: defaults)
        guard stored.style != style else { return }
        stored.style = style
        stored.save(to: defaults)
    }

    static func save(keepsHistory: Bool) {
        guard let defaults = UserDefaults.appGroup else { return }
        var stored = load(from: defaults)
        guard stored.keepsHistory != keepsHistory else { return }
        stored.keepsHistory = keepsHistory
        stored.save(to: defaults)
    }
}
