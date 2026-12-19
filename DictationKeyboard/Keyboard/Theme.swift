import DictationCore
import SwiftUI
import UIKit

/// "Ink & Champagne" for the keyboard: colors (from `DictationTheme`), metrics and fonts.
enum KeyboardTheme {
    // MARK: Colors (dynamic: they follow the view's light/dark trait)

    static let background = DictationTheme.background.uiColor
    static let characterKey = DictationTheme.characterKey.uiColor
    static let specialKey = DictationTheme.specialKey.uiColor
    static let popup = DictationTheme.popup.uiColor
    static let text = DictationTheme.text.uiColor
    static let secondaryText = DictationTheme.secondaryText.uiColor
    static let accent = DictationTheme.accent.uiColor
    /// Accent for glyphs on keys (darker in light mode for ≥3:1 on the special-key fill).
    static let accentGlyph = DictationTheme.accentGlyph.uiColor
    static let onAccent = DictationTheme.onAccent.uiColor
    static let keyHighlight = DictationTheme.keyHighlight.uiColor
    static let keyShadow = DictationTheme.keyShadow.uiColor

    /// A pressed character-fill key (characters, space): darker in light, lifted in dark.
    static let characterKeyPressed = ThemeColor(dark: DictationTheme.pressed.dark, light: DictationTheme.specialKey.light).uiColor
    /// A pressed special key flips toward the character fill, like the system keyboard.
    static let specialKeyPressed = ThemeColor(dark: DictationTheme.pressed.dark, light: DictationTheme.characterKey.light).uiColor
    static let accentPressed = ThemeColor(dark: DictationTheme.accent.dark, light: DictationTheme.accent.light,
                                          darkOpacity: 0.7, lightOpacity: 0.7).uiColor

    // MARK: Metrics

    static let stripHeight: CGFloat = 44
    static let rowHeight: CGFloat = 54
    static let totalHeight: CGFloat = stripHeight + 4 * rowHeight
    static let keyCornerRadius: CGFloat = 7
    static let horizontalGap: CGFloat = 6
    static let verticalGap: CGFloat = 10
    static let popupHeight: CGFloat = 46
    static let popupCornerRadius: CGFloat = 9

    // MARK: Fonts

    static let characterFont = UIFont.systemFont(ofSize: 23, weight: .regular)
    static let specialFont = UIFont.systemFont(ofSize: 15, weight: .medium)
    static let popupFont = UIFont.systemFont(ofSize: 32, weight: .regular)
    static let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
}

/// SwiftUI colors for the mic strip.
extension Color {
    static let keyboardText = DictationTheme.text.color
    static let keyboardSecondary = DictationTheme.secondaryText.color
    static let keyboardAccent = DictationTheme.accent.color
    /// Accent for small text on the strip (darker in light mode for contrast).
    static let keyboardAccentText = DictationTheme.accentGlyph.color
    static let keyboardBackground = DictationTheme.background.color
}
