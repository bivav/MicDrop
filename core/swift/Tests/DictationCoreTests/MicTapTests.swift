import Testing
@testable import DictationCore

/// The mic and the ✓ are in the same place: a double tap on the mic must not finish the dictation it started.
@Suite struct MicTapTests {
    private let start = ContinuousClock.now

    private func finishes(after milliseconds: Int) -> Bool {
        MicTap.finishes(at: start + .milliseconds(milliseconds), startedAt: start)
    }

    @Test func secondTapOfADoubleTapDoesNotFinish() {
        #expect(!finishes(after: 0))
        #expect(!finishes(after: 150))
        #expect(!finishes(after: 499))
    }

    @Test func laterTapFinishes() {
        #expect(finishes(after: 500))
        #expect(finishes(after: 60_000))
    }
}
