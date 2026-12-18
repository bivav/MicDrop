import SwiftUI
import UIKit

/// Key colors for light and dark keyboards.
enum KeyStyle {
    static func characterFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.42) : .white
    }

    static func specialFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.27) : Color(white: 0.68)
    }

    static func foreground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : .black
    }
}

/// One key. The whole cell (including the gap around the cap) is the touch target.
struct KeyView: View {
    let key: Key
    let model: KeyboardModel
    @Environment(\.colorScheme) private var scheme
    /// Resets on its own when the touch ends *or is cancelled* (system gesture, alert, view torn down).
    @GestureState private var isPressed = false

    var body: some View {
        if key == .globe {
            GlobeKey(model: model)
                .background(cap(fill: KeyStyle.specialFill(scheme)))
                .padding(.horizontal, 3)
                .padding(.vertical, 6)
        } else {
            ZStack {
                cap(fill: fill)
                label
                    .foregroundStyle(KeyStyle.foreground(scheme))
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 6)
            .overlay(alignment: .top) { popup }
            .contentShape(Rectangle())
            .zIndex(isPressed ? 1 : 0)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressed) { _, pressed, _ in pressed = true }
                    // Only a completed touch commits the key; a cancelled one just ends the press below.
                    .onEnded { _ in pressEnded() }
            )
            .onChange(of: isPressed) { _, pressed in
                if pressed { pressBegan() } else { pressReleased() }
            }
            .onDisappear { pressReleased() }
            .accessibilityElement()
            .accessibilityLabel(accessibilityName)
            .accessibilityAddTraits(.isKeyboardKey)
        }
    }

    // MARK: - Appearance

    private var isCharacter: Bool {
        if case .character = key { true } else { false }
    }

    private var fill: Color {
        // Character keys show the popup when pressed; every other key flips its fill instead.
        let usesCharacterFill = isCharacter || key == .space
        let flipped = isPressed && !isCharacter
        return usesCharacterFill != flipped ? KeyStyle.characterFill(scheme) : KeyStyle.specialFill(scheme)
    }

    private func cap(fill: Color) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(fill)
            .shadow(color: .black.opacity(0.25), radius: 0, x: 0, y: 1)
    }

    private var displayText: String? {
        switch key {
        case .character(let c): model.page == 0 && model.shift != .off ? c.uppercased() : c
        case .page(_, let label): label
        case .space: "space"
        case .returnKey: model.returnLabel
        default: nil
        }
    }

    @ViewBuilder private var label: some View {
        switch key {
        case .shift:
            Image(systemName: shiftSymbol).font(.system(size: 18, weight: .medium))
        case .backspace:
            Image(systemName: "delete.left").font(.system(size: 18, weight: .medium))
        case .character:
            Text(displayText ?? "").font(.system(size: 24))
        default:
            Text(displayText ?? "").font(.system(size: 16))
        }
    }

    private var shiftSymbol: String {
        switch model.shift {
        case .off: "shift"
        case .once: "shift.fill"
        case .locked: "capslock.fill"
        }
    }

    /// Enlarged character shown above the key while it is held.
    @ViewBuilder private var popup: some View {
        if isPressed, isCharacter, let text = displayText {
            Text(text)
                .font(.system(size: 32))
                .foregroundStyle(KeyStyle.foreground(scheme))
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(cap(fill: KeyStyle.characterFill(scheme)))
                .padding(.horizontal, -4)
                .offset(y: -46)
                .allowsHitTesting(false)
        }
    }

    private var accessibilityName: String {
        switch key {
        case .shift: "shift"
        case .backspace: "delete"
        default: displayText ?? ""
        }
    }

    // MARK: - Actions

    private func pressBegan() {
        model.keyFeedback()
        switch key {
        case .backspace: model.backspacePressBegan()
        case .shift: model.tapShift()
        default: break
        }
    }

    /// The press is over, whether completed or cancelled: stop anything that runs while held.
    private func pressReleased() {
        if key == .backspace { model.backspacePressEnded() }
    }

    /// A completed tap (not called for a cancelled touch).
    private func pressEnded() {
        switch key {
        case .character(let c): model.type(c)
        case .backspace: model.backspacePressEnded()
        case .page(let page, _): model.showPage(page)
        case .space: model.space()
        case .returnKey: model.returnKey()
        case .shift, .globe: break
        }
    }
}

/// The globe key is a real UIButton so the system can show its keyboard-switcher menu from it.
private struct GlobeKey: UIViewRepresentable {
    let model: KeyboardModel

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "globe", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18)), for: .normal)
        button.tintColor = .label
        button.accessibilityLabel = "Next keyboard"
        model.attachGlobe(button)
        return button
    }

    func updateUIView(_ uiView: UIButton, context: Context) {}
}
