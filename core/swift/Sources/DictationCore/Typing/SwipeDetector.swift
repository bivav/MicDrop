import Foundation

/// Tells a swipe from a tap that slid. One per finger; distances are in key widths, times in seconds.
///
/// A swipe goes at least a key away, quickly after touching down: 99.5% of recorded swipes are a key away within
/// 0.5 s. Right after a tapped letter it has to go farther, so that fast two-thumb typing never turns into one
/// (the idea of Android's open-source keyboard).
public struct SwipeDetector: Sendable {
    static let distance: Float = 1
    static let time = 0.5
    /// Just after a letter: 6 key widths and 0.3 s, easing to the normal limits over 0.5 s.
    static let distanceAfterLetter: Float = 6
    static let timeAfterLetter = 0.3
    static let settling = 0.5

    private let start: SIMD2<Float>
    private let startTime: TimeInterval
    private let lastLetter: TimeInterval?
    private var wentFast = false
    private var farthest: Float = 0
    public private(set) var isSwipe = false

    /// - Parameter lastLetter: when the last letter was tapped.
    public init(at start: SIMD2<Float>, time: TimeInterval, lastLetter: TimeInterval?) {
        self.start = start
        startTime = time
        self.lastLetter = lastLetter
    }

    /// The finger moved. True once it is a swipe; it stays one.
    public mutating func move(to point: SIMD2<Float>, time: TimeInterval) -> Bool {
        guard !isSwipe else { return true }
        let v = point - start
        farthest = max(farthest, (v * v).sum().squareRoot())
        let held = time - startTime
        if farthest >= Self.distance, held <= Self.time { wentFast = true }
        guard wentFast else { return false }
        let eased = lastLetter.map { min(1, max(0, (time - $0) / Self.settling)) } ?? 1
        let needed = Self.distanceAfterLetter + (Self.distance - Self.distanceAfterLetter) * Float(eased)
        isSwipe = farthest >= needed && held >= Self.timeAfterLetter * (1 - eased)
        return isSwipe
    }
}
