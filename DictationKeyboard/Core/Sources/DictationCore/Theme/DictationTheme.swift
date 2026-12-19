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

/// "Ink & Champagne": the palette shared by the app and the keyboard.
public enum DictationTheme {
    public static let background = ThemeColor(dark: 0x0E0F12, light: 0xF2EFE9)
    /// Character keys in the keyboard; cards in the app.
    public static let characterKey = ThemeColor(dark: 0x24262C, light: 0xFFFFFF)
    public static let specialKey = ThemeColor(dark: 0x18191D, light: 0xE1DCD2)
    /// Pressed keys and the character popup.
    public static let pressed = ThemeColor(dark: 0x30333A, light: 0xF8F6F1)
    public static let text = ThemeColor(dark: 0xEDEAE4, light: 0x1B1A18)
    public static let secondaryText = ThemeColor(dark: 0x8C8A85, light: 0x7A766E)
    /// Champagne.
    public static let accent = ThemeColor(dark: 0xD6B373, light: 0xA8823F)
    /// Accent for glyphs and small text: the light value is darkened to reach ≥3:1 on light special keys
    /// (#8A6A2E on #E1DCD2 ≈ 3.7:1).
    public static let accentGlyph = ThemeColor(dark: 0xD6B373, light: 0x8A6A2E)
    /// The character popup: lifted gray in dark, a warm near-white in light (read with a stronger shadow).
    public static let popup = ThemeColor(dark: 0x30333A, light: 0xFBF8F2)
    /// Text and symbols drawn on an accent fill.
    public static let onAccent = ThemeColor(dark: 0x0E0F12, light: 0x0E0F12)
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
