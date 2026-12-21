import CoreText
import UIKit

/// Draws emoji into images without filling up the keyboard's small memory allowance.
///
/// Drawing emoji the usual way (a label, or the shared system font) leaves a bitmap of every emoji ever shown in
/// the font's glyph cache, which is never emptied: about 90 MB for the full list, more than iOS lets a keyboard
/// use. The cache belongs to the font object, so this draws with its own copy of the font and replaces it every
/// few dozen emoji (measured: 15 MB instead of 104 MB for all of them, about 0.5 ms each).
@MainActor final class EmojiRenderer {
    private static let emojiPerFont = 40

    private let pointSize: CGFloat
    private let size: CGSize
    private let format = UIGraphicsImageRendererFormat()
    private let source: CGDataProvider?
    private var font: CTFont?
    private var drawnWithFont = 0
    private let images = NSCache<NSString, UIImage>()

    init(pointSize: CGFloat, scale: CGFloat) {
        self.pointSize = pointSize
        let side = (pointSize * 1.3).rounded(.up)
        size = CGSize(width: side, height: side)
        format.scale = scale
        format.opaque = false
        let url = CTFontCopyAttribute(Self.systemFont(pointSize), kCTFontURLAttribute) as? URL
        source = url.flatMap { CGDataProvider(url: $0 as CFURL) }
        images.countLimit = 100 // about two screenfuls, some 5 MB
    }

    func image(_ emoji: String) -> UIImage {
        if let image = images.object(forKey: emoji as NSString) { return image }
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: emoji, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): nextFont()]))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            cg.textPosition = CGPoint(x: (size.width - width) / 2, y: (size.height - ascent - descent) / 2 + descent)
            CTLineDraw(line, cg)
        }
        images.setObject(image, forKey: emoji as NSString)
        return image
    }

    private func nextFont() -> CTFont {
        if let font, drawnWithFont < Self.emojiPerFont {
            drawnWithFont += 1
            return font
        }
        drawnWithFont = 1
        // If this iOS keeps the font somewhere unreadable, the shared one still draws (only the memory saving is lost).
        let new = source.flatMap { CGFont($0) }.map { CTFontCreateWithGraphicsFont($0, pointSize, nil, nil) }
            ?? Self.systemFont(pointSize)
        font = new
        return new
    }

    private static func systemFont(_ size: CGFloat) -> CTFont {
        CTFontCreateWithName("AppleColorEmoji" as CFString, size, nil)
    }
}
