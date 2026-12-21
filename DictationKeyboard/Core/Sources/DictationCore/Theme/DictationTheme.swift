#if canImport(UIKit)
import SwiftUI
import UIKit
#endif

/// One color token with a dark and a light value, as 0xRRGGBB plus opacity.
public struct ThemeColor: Sendable, Equatable {
    public let dark: UInt32
    public let light: UInt32
    public let darkOpacity: Double
    public let lightOpacity: Double

    public init(dark: UInt32, light: UInt32, darkOpacity: Double = 1, lightOpacity: Double = 1) {
        self.dark = dark
        self.light = light
        self.darkOpacity = darkOpacity
        self.lightOpacity = lightOpacity
    }
}

/// "Black & White": the palette shared by the app and the keyboard. Neutral grays, and one accent that is
/// white on dark and near-black on light.
public enum DictationTheme {
    public static let background = ThemeColor(dark: 0x0F0F11, light: 0xF2F2F5)
    /// Character keys in the keyboard; cards in the app.
    public static let characterKey = ThemeColor(dark: 0x26262A, light: 0xFFFFFF)
    public static let text = ThemeColor(dark: 0xF5F5F7, light: 0x111113)
    public static let secondaryText = ThemeColor(dark: 0x98989F, light: 0x6A6A70)
    /// Filled controls (mic, ✓, active shift, send) and glyphs that stand out.
    public static let accent = ThemeColor(dark: 0xFFFFFF, light: 0x111113)
    /// Text and symbols drawn on an accent fill.
    public static let onAccent = ThemeColor(dark: 0x0F0F11, light: 0xFFFFFF)
    /// Dark keys: a 0.5 pt inner top line instead of a drop shadow.
    public static let keyHighlight = ThemeColor(dark: 0xFFFFFF, light: 0xFFFFFF, darkOpacity: 0.06, lightOpacity: 0)
    /// Light keys: soft shadow, y = 1, no blur.
    public static let keyShadow = ThemeColor(dark: 0x000000, light: 0x000000, darkOpacity: 0, lightOpacity: 0.08)
}

#if canImport(UIKit)
extension ThemeColor {
    /// A dynamic color that follows the trait collection's light/dark style.
    public var uiColor: UIColor {
        let token = self
        return UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: token.dark, alpha: token.darkOpacity)
                : UIColor(hex: token.light, alpha: token.lightOpacity)
        }
    }

    public var color: Color { Color(uiColor: uiColor) }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: Double) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: CGFloat(alpha))
    }
}
#endif
