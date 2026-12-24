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
