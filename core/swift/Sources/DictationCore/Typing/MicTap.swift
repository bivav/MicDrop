/// Whether a tap on the mic, ✓ or wave finishes the dictation being recorded.
public enum MicTap {
    /// The mic and the ✓ are in the same place, so the second tap of a double tap on the mic lands on the ✓.
    /// It must not finish the dictation the first one started.
    public static func finishes(at tap: ContinuousClock.Instant, startedAt start: ContinuousClock.Instant) -> Bool {
        tap - start >= .seconds(Design.Time.doubleTapMic)
    }

    /// Holding the mic finishes like a tap, and counts from when the finger came down. `hold`: when it was held long enough.
    public static func holdFinishes(at hold: ContinuousClock.Instant, startedAt start: ContinuousClock.Instant) -> Bool {
        finishes(at: hold - .seconds(Design.Time.holdForRaw), startedAt: start)
    }
}
