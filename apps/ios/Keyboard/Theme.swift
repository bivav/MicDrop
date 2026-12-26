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
    static let background = UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 0 : 1, alpha: 0.01) } // not in shared/design: only this iOS quirk needs it
    /// Key fills tuned to sit on iOS's panel (like the system keys: lifted in dark, white in light).
    static let characterKey = Design.Color.clearKey.uiColor
    static let specialKey = Design.Color.clearSpecialKey.uiColor
    static let popup = Design.Color.popup.uiColor
    static let text = Design.Color.text.uiColor
    static let secondaryText = Design.Color.secondaryText.uiColor
    static let accent = Design.Color.accent.uiColor
    static let onAccent = Design.Color.onAccent.uiColor
    /// Only below the key: the keys are see-through, so a shadow under all of it would darken them.
    static let keyEdge = Design.Color.clearKeyEdge.uiColor

    /// A pressed character-fill key (characters, space): toward the special fill in light, lifted in dark.
    static let characterKeyPressed = Design.Color.clearKeyPressed.uiColor
    /// A pressed special key flips toward the character fill, like the system keyboard.
    static let specialKeyPressed = Design.Color.clearSpecialKeyPressed.uiColor
    static let accentPressed = Design.Color.accentPressed.uiColor

    // MARK: Metrics. Where they differ from `Design.Size`, they are those of Apple's keyboard, measured on iOS 26:
    // the user goes from one to the other all day. Android keeps the shared ones, which fit the keyboards there.

    /// From the edge of the screen to the first key, the last key and the buttons above them: the same on both sides.
    static let sideMargin: CGFloat = 6.5 // not in shared/design: as on Apple's keyboard
    /// Above and below the buttons, up to the first key: as much as between them. In some apps iOS leaves 17 more above, draws
    /// nothing of ours there and never says which it is. So this much has to be ours, or in others they are at the edge.
    static let stripTop: CGFloat = 8 // not in shared/design: iOS leaves some above, but not in every app
    static let stripHeight = stripTop + Design.Size.stripMic + stripTop - verticalGap / 2 // not in shared/design: made of the ones here (half a gap belongs to the keys)
    /// The bar and the field a copied text is edited in: two whole lines.
    static let editorHeight = stripHeight + 60 // not in shared/design: two lines of text more than the strip
    /// Row pitch: every page has as many rows.
    static let rowHeight: CGFloat = 54 // not in shared/design: as on Apple's keyboard
    static let keysHeight = Design.Size.keyRows * rowHeight
    static let totalHeight = stripHeight + keysHeight
    static let keyCornerRadius: CGFloat = 8.5 // not in shared/design: as on Apple's keyboard
    static let horizontalGap: CGFloat = 6 // not in shared/design: as on Apple's keyboard
    static let verticalGap: CGFloat = 11 // not in shared/design: as on Apple's keyboard
    /// Left out on both sides before the row is shared out. Half a gap comes on top.
    static let keysInset = sideMargin - horizontalGap / 2 // not in shared/design: made of the ones here
    /// Shift and delete are this much narrower, on the side of the letters.
    static let shiftGap: CGFloat = 8 // not in shared/design: as on Apple's keyboard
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
