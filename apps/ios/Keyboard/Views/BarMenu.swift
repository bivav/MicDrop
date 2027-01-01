import DictationCore
import SwiftUI

/// The three dots of the bar, opened: the round button grows down into a small container, and each dot becomes one of
/// Clipboard, Undo and Redo, with Fix above them and, under a line, the language dictations are written in and the app's
/// Settings. iOS's own menu takes this one's place for the language. Undo and Redo leave it open for the next tap.
struct BarMenu: View {
    // not in shared/design: a test on the iPhone first
    /// As in Lucide's `ellipsis`.
    static let dot = Design.Size.icon * 2 / 24 + Design.Size.iconStroke, dotGap = Design.Size.icon * 7 / 24
    private static let button = Design.Size.stripMic, row = Design.Size.menuRow, inset: CGFloat = 4, corner: CGFloat = 22 // not in shared/design: only the iPhone has it
    private static let iconAt: CGFloat = 25, textAt: CGFloat = 46, font = UIFont.systemFont(ofSize: 15, weight: .medium) // not in shared/design: only the iPhone has it
    private static let line: CGFloat = 9, smallFont = UIFont.systemFont(ofSize: 12), arrow = Design.Size.icon, end: CGFloat = 16 // not in shared/design: only the iPhone has it

    private struct Option: Identifiable {
        enum Kind: Int {
            case fix, clipboard, undo, redo, language, settings

            /// Under the line.
            var isBelow: Bool { rawValue >= Kind.language.rawValue }
        }

        let kind: Kind, title: String, icon: LineIcon
        /// The dot that becomes its icon, from the left. Fix and those under the line have none: they grow out of the first.
        var dot: Int?
        /// How far the icon turns when it is tapped.
        var turn = 0.0
        /// Its place, from the top.
        var id: Int { kind.rawValue }
        var top: CGFloat { inset + CGFloat(id) * row + (kind.isBelow ? line : 0) }
        static let all = [Option(kind: .fix, title: Strings.Strip.fix, icon: .spellCheck),
                          Option(kind: .clipboard, title: Strings.Clipboard.title, icon: .copy, dot: 0),
                          Option(kind: .undo, title: Strings.Strip.undo, icon: .undo2, dot: 1, turn: -28),
                          Option(kind: .redo, title: Strings.Strip.redo, icon: .redo2, dot: 2, turn: 28),
                          Option(kind: .language, title: Strings.Settings.writesIn, icon: .languages),
                          Option(kind: .settings, title: Strings.Strip.settings, icon: .settings)]
    }

    private static let size: CGSize = {
        func width(_ text: String, _ font: UIFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        let text = Option.all.map { width($0.title, font) + ($0.kind == .language ? arrow + 8 : 0) } // not in shared/design: only the iPhone has it
            + ([nil] + WritingLanguage.allCases).map { width(LanguageButton.name(of: $0), smallFont) + arrow + 8 } // not in shared/design: only the iPhone has it
        return CGSize(width: (textAt + (text.max() ?? 0) + end).rounded(.up), height: CGFloat(Option.all.count) * row + line + 2 * inset)
    }()

    /// Where the dots are in a bar so wide: always beside the mic.
    static func home(in width: CGFloat) -> CGRect {
        CGRect(x: width - KeyboardTheme.sideMargin - 2 * button - 8, y: KeyboardTheme.stripTop, width: button, height: button)
    }

    static func open(in width: CGFloat) -> CGRect {
        let home = home(in: width)
        return CGRect(x: home.maxX - size.width, y: home.minY, width: size.width, height: size.height)
    }

    /// Without keys, Return and Delete are between them and the mic, and the bar is at the bottom of a keyboard that has grown for them.
    static func bareHome(in space: CGSize) -> CGRect {
        home(in: space.width).offsetBy(dx: -2 * (button + 8), dy: space.height - KeyboardTheme.bareHeight)
    }

    static func bareOpen(in space: CGSize) -> CGRect {
        let home = bareHome(in: space)
        return CGRect(x: max(KeyboardTheme.sideMargin, home.maxX - size.width), y: home.maxY - size.height, width: size.width, height: size.height)
    }

    /// How tall a keyboard without keys is while they are open.
    static var bareHeight: CGFloat { size.height + 2 * KeyboardTheme.stripTop }

    let model: KeyboardModel
    let onClosed: () -> Void
    @State private var isOpen = false
    @State private var taps = Option.all.map { _ in 0 }
    @State private var languages = LanguageButton()
    /// iOS's menu with the languages is there, and this one out of its way.
    @State private var showsLanguages = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { space in
            let home = model.isBare ? Self.bareHome(in: space.size) : Self.home(in: space.size.width)
            let open = model.isBare ? Self.bareOpen(in: space.size) : Self.open(in: space.size.width), place = isOpen || reduceMotion ? open : home
            Placed(view: languages).frame(width: home.width, height: home.height).offset(x: home.minX, y: open.minY) // with room below
                .allowsHitTesting(false)
            container
                .frame(width: place.width, height: place.height, alignment: .topLeading)
                .barGlass(.rect(cornerRadius: isOpen ? Self.corner : Self.button / 2, style: .continuous))
                .opacity(isOpen || !reduceMotion && model.offersMenu ? 1 : 0)
                .offset(x: place.minX, y: place.minY)
                .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.24), value: isOpen)
                .opacity(showsLanguages ? 0 : 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { model.closeMenu() }
        .onAppear { change() }
        .onChange(of: model.isMenuOpen) { change() }
    }

    private func change() {
        if model.isMenuOpen { showsLanguages = false } else { languages.close() }
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.24), completionCriteria: .logicallyComplete) {
            isOpen = model.isMenuOpen
        } completion: {
            guard !model.isMenuOpen else { return } // opened again
            model.showsMenu = false
            onClosed()
        }
    }

    private var container: some View {
        ZStack(alignment: .topLeading) {
            Divider()
                .frame(width: Self.size.width - 2 * Self.end, height: Self.line)
                .offset(x: Self.end, y: Self.inset + CGFloat(Option.Kind.language.rawValue) * Self.row)
                .opacity(isOpen ? 1 : 0)
            ForEach(Option.all) { option in
                button(option)
                sign(option)
            }
        }
    }

    private func button(_ option: Option) -> some View {
        Button { tapped(option) } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(option.title).font(Font(Self.font)).foregroundStyle(Color.keyboardText)
                    if option.kind == .language {
                        Text(LanguageButton.name(of: model.writesIn)).font(Font(Self.smallFont)).foregroundStyle(Color.keyboardSecondary)
                    }
                }
                .fixedSize()
                Spacer(minLength: 0)
                if option.kind == .language {
                    Image(line: .chevronRight, size: Self.arrow).foregroundStyle(Color.keyboardSecondary)
                }
            }
            .padding(.leading, Self.textAt)
            .padding(.trailing, Self.end)
            .frame(width: Self.size.width, height: Self.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRow())
        .disabled(!isOn(option))
        .accessibilityLabel(option.kind == .fix ? Strings.Strip.fixSpoken : option.title)
        .accessibilityValue(option.kind == .language ? LanguageButton.name(of: model.writesIn) : "")
        .accessibilityHint(option.kind == .fix ? Strings.Strip.fixHint : "")
        .offset(x: isOpen || reduceMotion ? 0 : -14, y: option.top)
        .blur(radius: isOpen || reduceMotion ? 0 : 4)
        .opacity(isOpen ? isOn(option) ? 1 : 0.35 : 0)
        .animation(isOpen ? .easeOut(duration: 0.22).delay(0.1 + 0.035 * Double(option.id)) : .easeOut(duration: 0.1), value: isOpen)
    }

    /// The dot that becomes an icon.
    private func sign(_ option: Option) -> some View {
        let isIcon = isOpen || reduceMotion, isStill = reduceMotion
        return ZStack {
            Circle().frame(width: Self.dot, height: Self.dot)
                .scaleEffect(isIcon ? 2.4 : 1)
                .opacity(isIcon || option.dot == nil ? 0 : 1)
            Image(line: option.icon)
                .scaleEffect(isIcon ? 1 : 0.2)
                .opacity(isIcon ? isOn(option) ? 1 : 0.35 : 0)
                .keyframeAnimator(initialValue: 0.0, trigger: taps[option.id]) { icon, turn in
                    icon.rotationEffect(.degrees(isStill ? 0 : turn))
                } keyframes: { _ in
                    CubicKeyframe(option.turn, duration: 0.1)
                    SpringKeyframe(0, duration: 0.35, spring: .bouncy)
                }
        }
        .foregroundStyle(Color.keyboardText)
        .position(isIcon ? CGPoint(x: Self.iconAt, y: option.top + 0.5 * Self.row)
                  : CGPoint(x: Self.button / 2 + CGFloat((option.dot ?? 0) - 1) * Self.dotGap, y: Self.button / 2))
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.3).delay(isOpen ? 0.03 * Double(option.id) : 0), value: isOpen)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func isOn(_ option: Option) -> Bool {
        switch option.kind {
        case .fix: model.canFix
        case .clipboard, .language: true
        case .undo: model.canUndo
        case .redo: model.canRedo
        case .settings: model.canOpenSettings
        }
    }

    private func tapped(_ option: Option) {
        taps[option.id] += 1
        switch option.kind {
        case .fix: model.fixTypos()
        case .undo: model.undo()
        case .redo: model.redo()
        case .clipboard:
            model.keyFeedback(click: true)
            model.openClipboard()
        case .language:
            model.keyFeedback(click: true)
            languages.open(chosen: model.writesIn) { model.write(in: $0) } onEnd: {
                model.showsMenu = false // iOS's menu goes back into the dots
                model.closeMenu()
            }
            withAnimation(.easeOut(duration: 0.15)) { showsLanguages = true }
        case .settings:
            model.keyFeedback(click: true)
            model.closeMenu()
            if let address = AppSettings.address { openURL(address) }
        }
    }
}

private struct MenuRow: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background {
            RoundedRectangle(cornerRadius: 18, style: .continuous) // not in shared/design: only the iPhone has it
                .fill(Design.Color.chipSelected.color)
                .padding(.horizontal, 4) // not in shared/design: only the iPhone has it
                .opacity(configuration.isPressed ? 1 : 0)
        }
    }
}
