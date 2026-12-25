import DictationCore
import SwiftUI

/// Two colours: the warm one is always your voice, the cool one a setting that is on.
enum Look {
    static let voice = MacDesign.Color.voice.onMac
    static let on = MacDesign.Color.on.onMac
}

extension ThemeColor {
    /// The light or the dark one, as the window looks.
    var onMac: Color {
        Color(nsColor: NSColor(name: nil) { look in
            let isDark = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255,
                           alpha: isDark ? darkOpacity : lightOpacity)
        })
    }
}
