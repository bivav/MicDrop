import CoreGraphics
import Testing
@testable import DictationCore

@Suite struct KeyHitResolverTests {
    // Two keys 30 pt wide with a 6 pt gap, and a second row 10 pt below.
    let rects = [CGRect(x: 0, y: 0, width: 30, height: 40),
                 CGRect(x: 36, y: 0, width: 30, height: 40),
                 CGRect(x: 0, y: 50, width: 66, height: 40)]

    @Test func pointInsideKeyHitsThatKey() {
        #expect(KeyHitResolver.index(at: CGPoint(x: 40, y: 20), in: rects) == 1)
    }

    @Test func horizontalGapGoesToNearestKey() {
        #expect(KeyHitResolver.index(at: CGPoint(x: 32, y: 20), in: rects) == 0)
        #expect(KeyHitResolver.index(at: CGPoint(x: 35, y: 20), in: rects) == 1)
    }

    @Test func verticalGapGoesToNearestRow() {
        #expect(KeyHitResolver.index(at: CGPoint(x: 10, y: 42), in: rects) == 0)
        #expect(KeyHitResolver.index(at: CGPoint(x: 10, y: 48), in: rects) == 2)
    }

    @Test func outsideMarginStillHitsAKey() {
        #expect(KeyHitResolver.index(at: CGPoint(x: -5, y: 20), in: rects) == 0)
        #expect(KeyHitResolver.index(at: CGPoint(x: 100, y: 95), in: rects) == 2)
    }

    @Test func noKeysNoHit() {
        #expect(KeyHitResolver.index(at: .zero, in: []) == nil)
    }
}

@Suite struct TouchRolloverTests {
    typealias Rollover = TouchRollover<Int, String>

    @Test func tapCommitsOnRelease() {
        var r = Rollover()
        let v1 = r.begin(1, on: "a", mode: .commitOnRelease)
        #expect(v1.isEmpty)
        #expect(r.pressedKeys == ["a"])
        let v2 = r.end(1)
        #expect(v2 == .commit("a"))
        #expect(r.pressedKeys.isEmpty)
    }

    @Test func rolloverCommitsEarlierTouchFirst() {
        var r = Rollover()
        var typed: [String] = []
        r.begin(1, on: "h", mode: .commitOnRelease)
        typed += r.begin(2, on: "i", mode: .commitOnRelease)   // "h" still down when "i" lands
        #expect(typed == ["h"])
        #expect(r.pressedKeys == ["i"])                         // the spent "h" no longer looks pressed
        if case .commit(let k) = r.end(1) { typed.append(k) }    // lifting "h" commits nothing more
        if case .commit(let k) = r.end(2) { typed.append(k) }
        #expect(typed == ["h", "i"])
    }

    @Test func rolloverKeepsOrderAcrossThreeFingers() {
        var r = Rollover()
        var typed: [String] = []
        r.begin(1, on: "a", mode: .commitOnRelease)
        typed += r.begin(2, on: "b", mode: .commitOnRelease)
        typed += r.begin(3, on: "c", mode: .commitOnRelease)
        for t in [2, 1, 3] { if case .commit(let k) = r.end(t) { typed.append(k) } }
        #expect(typed == ["a", "b", "c"])
    }

    @Test func flushBeforeResolvingCommitsThenBeginReturnsNothing() {
        var r = Rollover()
        r.begin(1, on: "a", mode: .commitOnRelease)
        let v3 = r.flush()
        #expect(v3 == ["a"])
        let v4 = r.begin(2, on: "b", mode: .commitOnRelease)
        #expect(v4.isEmpty)
    }

    @Test func cancelledTouchCommitsNothing() {
        var r = Rollover()
        r.begin(1, on: "a", mode: .commitOnRelease)
        let v5 = r.cancel(1)
        #expect(v5 == .none)
        let v6 = r.end(1)
        #expect(v6 == .none)
        #expect(r.pressedKeys.isEmpty)
    }

    @Test func cancelledHoldEndsTheHold() {
        var r = Rollover()
        r.begin(1, on: "delete", mode: .hold)
        let v7 = r.cancel(1)
        #expect(v7 == .endHold("delete"))
    }

    @Test func moveRetargetsPendingTouch() {
        var r = Rollover()
        r.begin(1, on: "a", mode: .commitOnRelease)
        let v8 = r.move(1, to: "s")
        #expect(v8)
        let v9 = r.move(1, to: "s")
        #expect(!v9)
        #expect(r.pendingKey == "s")
        let v10 = r.end(1)
        #expect(v10 == .commit("s"))
    }

    @Test func holdKeysDoNotRetargetAndEndOnRelease() {
        var r = Rollover()
        r.begin(1, on: "delete", mode: .hold)
        let v11 = r.move(1, to: "m")
        #expect(!v11)
        let v12 = r.end(1)
        #expect(v12 == .endHold("delete"))
    }

    @Test func newTouchCommitsPendingButKeepsHold() {
        var r = Rollover()
        r.begin(1, on: "delete", mode: .hold)
        r.begin(2, on: "a", mode: .commitOnRelease)
        let v13 = r.begin(3, on: "b", mode: .commitOnRelease)
        #expect(v13 == ["a"])
        #expect(r.pressedKeys == ["delete", "b"])
        let v14 = r.cancelAll()
        #expect(v14 == ["delete"])
        #expect(r.pressedKeys.isEmpty)
    }

    @Test func spentTouchDoesNotRetarget() {
        var r = Rollover()
        r.begin(1, on: "a", mode: .commitOnRelease)
        r.begin(2, on: "b", mode: .commitOnRelease)
        #expect(!r.isPending(1))
        let v15 = r.move(1, to: "s")
        #expect(!v15)
    }
}

@Suite struct HoldInteractionTests {
    typealias Rollover = TouchRollover<Int, String>

    @Test func newKeyEndsLiveBackspaceHoldAndItsLiftDoesNothing() {
        var r = Rollover()
        r.begin(1, on: "delete", mode: .hold)
        let ended = r.endHolds { $0 == "delete" }
        #expect(ended == ["delete"])
        #expect(!r.isHeld(1))
        r.begin(2, on: "a", mode: .commitOnRelease)
        let lift = r.end(1)
        #expect(lift == .none)
        let typed = r.end(2)
        #expect(typed == .commit("a"))
    }

    @Test func secondBackspaceRestartsAndFirstLiftDoesNotStopIt() {
        var r = Rollover()
        r.begin(1, on: "delete", mode: .hold)
        let ended = r.endHolds { $0 == "delete" }       // second finger lands on delete
        r.begin(2, on: "delete", mode: .hold)
        #expect(ended == ["delete"])
        let firstLift = r.end(1)
        #expect(firstLift == .none)                      // must not stop the second hold
        #expect(r.isHeld(2))
        let secondLift = r.end(2)
        #expect(secondLift == .endHold("delete"))
    }

    @Test func endHoldsLeavesOtherHoldsAlone() {
        var r = Rollover()
        r.begin(1, on: "shift", mode: .hold)
        r.begin(2, on: "delete", mode: .hold)
        let ended = r.endHolds { $0 == "delete" }
        #expect(ended == ["delete"])
        #expect(r.isHeld(1))
        #expect(r.pressedKeys == ["shift"])
    }

    @Test func heldShiftKeepsEveryLetterUppercase() {
        var shift = TypingRules.nextShift(after: .off, doubleTap: false)   // press shift
        for _ in 0..<3 { shift = TypingRules.shiftAfterCharacter(shift, shiftHeld: true) }
        #expect(shift == .once)
        #expect(TypingRules.shiftAfterHoldRelease(shift, typedDuringHold: true) == .off)
    }

    /// Typing fast, shift often lifts just before the letter pressed with it.
    @Test func aLetterPressedWithShiftIsACapitalEvenIfShiftLiftsFirst() {
        func release(_ s: ShiftState, typed: Bool) -> ShiftState {
            TypingRules.shiftAfterHoldRelease(s, typedDuringHold: typed, letterPressed: true)
        }
        #expect(release(.off, typed: false) == .once)  // at a sentence's start
        #expect(release(.once, typed: true) == .once)  // the last letter of "HEY"
        #expect(release(.locked, typed: true) == .locked)
    }

    @Test func shiftTapUnchanged() {
        #expect(TypingRules.shiftAfterHoldRelease(.once, typedDuringHold: false) == .once)
        #expect(TypingRules.shiftAfterCharacter(.once) == .off)
        #expect(TypingRules.shiftAfterHoldRelease(.locked, typedDuringHold: true) == .locked)
    }
}
