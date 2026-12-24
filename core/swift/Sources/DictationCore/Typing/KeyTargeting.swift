import CoreGraphics
import Foundation

/// Decides which key a tap meant, like SwiftKey and the system keyboard: a tap well inside a key always types
/// it, but one near a key's edge or in the gap between keys goes to whichever nearby key is likelier, judging by
/// both distance and the letter typed before it (after "th", a tap between e and r or e and 3 is an e).
public enum KeyTargeting {
    /// The protected middle of each key: inset by this fraction of its width and height on every side.
    public static let coreInset: CGFloat = 0.2
    /// How much the letter model counts against distance.
    public static let languageWeight = 0.6
    /// Spread of a tap around the key it meant, in key widths/heights.
    static let sigma: CGFloat = 0.55

    /// - Parameters:
    ///   - rects: the visible key rects (gaps excluded).
    ///   - characters: what each key types, lowercased (nil for space, shift, backspace...). Only character keys
    ///     take part in the guess; a tap that lands on any other key stays there.
    ///   - previous: the character before the cursor (nil at the start of the field).
    public static func index(at point: CGPoint, in rects: [CGRect], characters: [Character?],
                             previous: Character?) -> Int? {
        guard let hit = KeyHitResolver.index(at: point, in: rects) else { return nil }
        guard hit < characters.count, let hitChar = characters[hit] else { return hit }
        let hitRect = rects[hit]
        if hitRect.insetBy(dx: hitRect.width * coreInset, dy: hitRect.height * coreInset).contains(point) {
            return hit
        }
        var best = (index: hit, score: score(point, rects[hit], hitChar, previous))
        for (i, rect) in rects.enumerated() where i != hit && i < characters.count {
            guard let c = characters[i] else { continue }
            // Neighbours only: the key's centre within about one key of the tap.
            let dx = abs(point.x - rect.midX) / max(1, rect.width)
            let dy = abs(point.y - rect.midY) / max(1, rect.height)
            guard dx <= 1.2, dy <= 1.2 else { continue }
            let s = score(point, rect, c, previous)
            if s > best.score { best = (i, s) }
        }
        return best.index
    }

    private static func score(_ point: CGPoint, _ rect: CGRect, _ c: Character, _ previous: Character?) -> Double {
        let dx = (point.x - rect.midX) / max(1, rect.width)
        let dy = (point.y - rect.midY) / max(1, rect.height)
        let geometric = -Double(dx * dx + dy * dy) / Double(2 * sigma * sigma)
        return geometric + languageWeight * LetterModel.logProbability(of: c, after: previous)
    }
}
