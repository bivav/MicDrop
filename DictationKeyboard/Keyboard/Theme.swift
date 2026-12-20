import DictationCore
import SwiftUI
import UIKit

/// "Ink & Champagne" for the keyboard: colors (accents from `DictationTheme`, keys tuned for iOS's panel), metrics and fonts.
enum KeyboardTheme {
    // MARK: Colors (dynamic: they follow the view's light/dark trait)

    /// The keyboard is see-through: iOS's own keyboard panel shows behind the keys, so the band iOS sometimes
    /// adds above the keyboard (after switching keyboards) and its globe/mic bar below blend with it.
    /// Not fully clear: iOS doesn't deliver touches on a custom keyboard's fully transparent pixels, which made
    /// taps in the gaps between keys vanish. 1% black is invisible but keeps every point of the keyboard live.
    static let background = UIColor(white: 0, alpha: 0.01)
    /// Key fills tuned to sit on iOS's panel (like the system keys: lifted in dark, white in light).
    static let characterKey = ThemeColor(dark: 0x4A4B50, light: 0xFFFFFF).uiColor
    static let specialKey = ThemeColor(dark: 0x2E2F34, light: 0xD3D0CA).uiColor
    static let popup = ThemeColor(dark: 0x5B5C62, light: 0xFFFFFF).uiColor
    static let text = DictationTheme.text.uiColor
    static let secondaryText = DictationTheme.secondaryText.uiColor
    static let accent = DictationTheme.accent.uiColor
    /// Accent for glyphs on keys (darker in light mode: #8A6A2E on #D3D0CA ≈ 3.1:1).
    static let accentGlyph = DictationTheme.accentGlyph.uiColor
    static let onAccent = DictationTheme.onAccent.uiColor
    static let keyHighlight = DictationTheme.keyHighlight.uiColor
    /// A soft drop shadow in both modes, as keys on iOS's panel have.
    static let keyShadow = ThemeColor(dark: 0x000000, light: 0x000000, darkOpacity: 0.25, lightOpacity: 0.2).uiColor

    /// A pressed character-fill key (characters, space): toward the special fill in light, lifted in dark.
    static let characterKeyPressed = ThemeColor(dark: 0x606168, light: 0xD3D0CA).uiColor
    /// A pressed special key flips toward the character fill, like the system keyboard.
    static let specialKeyPressed = ThemeColor(dark: 0x4A4B50, light: 0xFFFFFF).uiColor
    static let accentPressed = ThemeColor(dark: DictationTheme.accent.dark, light: DictationTheme.accent.light,
                                          darkOpacity: 0.7, lightOpacity: 0.7).uiColor

    // MARK: Metrics

    static let stripHeight: CGFloat = 48
    /// Row pitch: every page has 5 rows (number row + 3 rows + bottom row), like SwiftKey.
    static let rowHeight: CGFloat = 58
    static let keyRows: CGFloat = 5
    /// 338 pt in all.
    static let totalHeight: CGFloat = stripHeight + keyRows * rowHeight
    static let keyCornerRadius: CGFloat = 7
    static let horizontalGap: CGFloat = 4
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
