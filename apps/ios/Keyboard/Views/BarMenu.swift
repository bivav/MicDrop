import DictationCore
import SwiftUI

/// The three dots of the bar, opened: the round button grows down into a small container, and each dot becomes one of
/// Clipboard, Undo and Redo. Undo and Redo leave it open for the next tap.
struct BarMenu: View {
    // not in shared/design: a test on the iPhone first
    static let dot: CGFloat = 4.5, dotGap: CGFloat = 7 // not in shared/design: only the iPhone has it
    private static let button = Design.Size.stripMic, row: CGFloat = 42, inset: CGFloat = 4, corner: CGFloat = 22 // not in shared/design: only the iPhone has it
    private static let iconAt: CGFloat = 25, textAt: CGFloat = 46, font = UIFont.systemFont(ofSize: 15, weight: .medium) // not in shared/design: only the iPhone has it

    private struct Option: Identifiable {
        let id: Int, title: String, icon: String
        /// How far the icon turns when it is tapped.
        var turn = 0.0
        static let all = [Option(id: 0, title: Strings.Clipboard.title, icon: "clipboard"),
                          Option(id: 1, title: Strings.Strip.undo, icon: "arrow.uturn.backward", turn: -28),
                          Option(id: 2, title: Strings.Strip.redo, icon: "arrow.uturn.forward", turn: 28)]
    }

    private static let size: CGSize = {
        let text = Option.all.map { ($0.title as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return CGSize(width: (textAt + text + 18).rounded(.up), height: CGFloat(Option.all.count) * row + 2 * inset)
    }()

    /// Where the dots are in a bar so wide: always beside the mic.
    static func home(in width: CGFloat) -> CGRect {
        CGRect(x: width - KeyboardTheme.sideMargin - 2 * button - 8, y: KeyboardTheme.stripTop, width: button, height: button)
    }

    static func open(in width: CGFloat) -> CGRect {
        let home = home(in: width)
        return CGRect(x: home.maxX - size.width, y: home.minY, width: size.width, height: size.height)
    }

    let model: KeyboardModel
    let onClosed: () -> Void
    @State private var isOpen = false
    @State private var taps = [0, 0, 0]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            let place = isOpen || reduceMotion ? Self.open(in: space.size.width) : Self.home(in: space.size.width)
            container
                .frame(width: place.width, height: place.height, alignment: .topLeading)
                .barGlass(.rect(cornerRadius: isOpen ? Self.corner : Self.button / 2, style: .continuous))
                .opacity(isOpen || !reduceMotion && model.offersMenu ? 1 : 0)
                .offset(x: place.minX, y: place.minY)
                .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.24), value: isOpen)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { model.closeMenu() }
        .onAppear { change() }
        .onChange(of: model.isMenuOpen) { change() }
    }

    private func change() {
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
            ForEach(Option.all) { option in
                button(option)
                sign(option)
            }
        }
    }

    private func button(_ option: Option) -> some View {
        Button { tapped(option) } label: {
            Text(option.title)
                .font(Font(Self.font))
                .foregroundStyle(Color.keyboardText)
                .fixedSize()
                .padding(.leading, Self.textAt)
                .frame(width: Self.size.width, height: Self.row, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(MenuRow())
        .disabled(!isOn(option))
        .offset(x: isOpen || reduceMotion ? 0 : -14, y: Self.inset + CGFloat(option.id) * Self.row)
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
                .opacity(isIcon ? 0 : 1)
            Image(systemName: option.icon).font(.system(size: 16, weight: .semibold)) // not in shared/design: the size of a symbol in its button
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
        .position(isIcon ? CGPoint(x: Self.iconAt, y: Self.inset + (CGFloat(option.id) + 0.5) * Self.row)
                  : CGPoint(x: Self.button / 2 + CGFloat(option.id - 1) * Self.dotGap, y: Self.button / 2))
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.3).delay(isOpen ? 0.03 * Double(option.id) : 0), value: isOpen)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func isOn(_ option: Option) -> Bool {
        switch option.id {
        case 1: model.canUndo
        case 2: model.canRedo
        default: true
        }
    }

    private func tapped(_ option: Option) {
        taps[option.id] += 1
        switch option.id {
        case 1: model.undo()
        case 2: model.redo()
        default:
            model.keyFeedback(click: true)
            model.openClipboard()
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
