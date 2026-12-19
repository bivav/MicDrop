import CoreGraphics

/// Maps a touch point to a key, so a touch anywhere on the key area lands on some key.
public enum KeyHitResolver {
    /// Index of the first rect containing `point`, else of the rect nearest to it
    /// (gaps between keys and the outer margins never drop a tap). Nil only when `rects` is empty.
    public static func index(at point: CGPoint, in rects: [CGRect]) -> Int? {
        if let hit = rects.firstIndex(where: { $0.contains(point) }) { return hit }
        var best: (index: Int, distance: CGFloat)?
        for (i, rect) in rects.enumerated() {
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            let distance = dx * dx + dy * dy
            if best == nil || distance < best!.distance { best = (i, distance) }
        }
        return best?.index
    }
}
