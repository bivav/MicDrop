import DictationCore
import SwiftUI
import UIKit

/// "Black & White" for the keyboard: `Design` (generated from `shared/design`) as
/// UIKit and SwiftUI types.
enum KeyboardTheme {
    // MARK: Colors (dynamic: they follow the view's light/dark trait)

    /// The keyboard is see-through: iOS's own keyboard panel shows behind the keys, so the band iOS sometimes
    /// adds above the keyboard (after switching keyboards) and its globe/mic bar below blend with it.
    /// Not fully clear: iOS doesn't deliver touches on a custom keyboard's fully transparent pixels, which made
    /// taps in the gaps between keys vanish. 1% black is invisible but keeps every point of the keyboard live.
    static let background = UIColor(white: 0, alpha: 0.01) // not in shared/design: only this iOS quirk needs it
    /// Key fills tuned to sit on iOS's panel (like the system keys: lifted in dark, white in light).
    static let characterKey = Design.Color.key.uiColor
    static let specialKey = Design.Color.specialKey.uiColor
    static let popup = Design.Color.popup.uiColor
    static let text = Design.Color.text.uiColor
    static let secondaryText = Design.Color.secondaryText.uiColor
    static let accent = Design.Color.accent.uiColor
    static let onAccent = Design.Color.onAccent.uiColor
    static let keyHighlight = Design.Color.keyHighlight.uiColor
    /// A soft drop shadow in both modes, as keys on iOS's panel have.
    static let keyShadow = Design.Color.keyShadow.uiColor

    /// A pressed character-fill key (characters, space): toward the special fill in light, lifted in dark.
    static let characterKeyPressed = Design.Color.keyPressed.uiColor
    /// A pressed special key flips toward the character fill, like the system keyboard.
    static let specialKeyPressed = Design.Color.specialKeyPressed.uiColor
    static let accentPressed = Design.Color.accentPressed.uiColor

    // MARK: Metrics

    static let stripHeight = Design.Size.strip
    /// Row pitch: every page has as many rows.
    static let rowHeight = Design.Size.keyRow
    static let keysHeight = Design.Size.keyRows * rowHeight
    static let totalHeight = stripHeight + keysHeight
    static let keyCornerRadius = Design.Size.keyCorner
    static let horizontalGap = Design.Size.keyGapHorizontal
    static let verticalGap = Design.Size.keyGapVertical
    static let popupHeight = Design.Size.popupHeight
    static let popupCornerRadius = Design.Size.popupCorner

    // MARK: Fonts

    static let characterFont = UIFont.systemFont(ofSize: Design.Size.keyText, weight: .regular)
    static let specialFont = UIFont.systemFont(ofSize: Design.Size.keySpecialText, weight: .medium)
    static let popupFont = UIFont.systemFont(ofSize: Design.Size.popupText, weight: .regular)
    static let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: Design.Size.keySymbol, weight: .medium)
}

/// SwiftUI colors for the mic strip.
extension Color {
    static let keyboardText = Design.Color.text.color
    static let keyboardSecondary = Design.Color.secondaryText.color
    static let keyboardAccent = Design.Color.accent.color
    /// Glyphs and text on an accent fill.
    static let keyboardOnAccent = Design.Color.onAccent.color
    /// Round buttons and pills on the voice screen: the same fill as a character key.
    static let keyboardKey = Color(uiColor: KeyboardTheme.characterKey)
}

extension UIScrollView {
    /// iOS blurs what is near the edge of a scroll view, and moves it out of the way of bars. Nothing is over the edges here.
    func keepsEdgesClear() {
        contentInsetAdjustmentBehavior = .never
        if #available(iOS 26, *) { // the pictures are drawn on an older one
            for edge in [topEdgeEffect, bottomEdgeEffect, leftEdgeEffect, rightEdgeEffect] { edge.isHidden = true }
        }
    }
}
