import CoreGraphics
@testable import DictationCore
import Testing

/// A row "1 2 3" above a row "w e r", keys 36×48 with 4 pt gaps horizontally and 10 pt vertically.
private let w: CGFloat = 36, h: CGFloat = 48, gapX: CGFloat = 4, gapY: CGFloat = 10
private func rect(col: Int, row: Int) -> CGRect {
    CGRect(x: CGFloat(col) * (w + gapX), y: CGFloat(row) * (h + gapY), width: w, height: h)
}
private let chars: [Character?] = ["2", "3", "4", "w", "e", "r", nil]
private let rects: [CGRect] = [rect(col: 0, row: 0), rect(col: 1, row: 0), rect(col: 2, row: 0),
                               rect(col: 0, row: 1), rect(col: 1, row: 1), rect(col: 2, row: 1),
                               CGRect(x: 0, y: 2 * (h + gapY), width: 3 * w + 2 * gapX, height: h)] // space
private func key(_ p: CGPoint, after prev: Character?) -> Character? {
    KeyTargeting.index(at: p, in: rects, characters: chars, previous: prev).flatMap { chars[$0] }
}
private let e = rects[4], r = rects[5]

struct KeyTargetingTests {
    @Test func letterModelKnowsCommonPairs() {
        #expect(LetterModel.logProbability(of: "u", after: "q") > LetterModel.logProbability(of: "w", after: "q"))
        #expect(LetterModel.logProbability(of: "e", after: "h") > LetterModel.logProbability(of: "r", after: "h"))
        #expect(LetterModel.logProbability(of: "e", after: "H") == LetterModel.logProbability(of: "e", after: "h"))
        #expect(LetterModel.logProbability(of: "3", after: "h") < LetterModel.logProbability(of: "e", after: "h"))
        #expect(LetterModel.logProbability(of: "3", after: "2") > LetterModel.logProbability(of: "3", after: "h"))
        // Non-Latin or punctuation context is a word start, not a crash.
        #expect(LetterModel.logProbability(of: "t", after: "क") == LetterModel.logProbability(of: "t", after: nil))
    }

    @Test func centreOfAKeyAlwaysTypesIt() {
        // r is unlikely after h, but a tap in the middle of r is an r.
        #expect(key(CGPoint(x: r.midX, y: r.midY), after: "h") == "r")
        #expect(key(CGPoint(x: rects[1].midX, y: rects[1].midY), after: "h") == "3")
    }

    @Test func gapBetweenLettersGoesToTheLikelierLetter() {
        let gap = CGPoint(x: e.maxX + gapX / 2, y: e.midY)
        #expect(key(gap, after: "h") == "e") // "the"
        #expect(key(gap, after: "o") == "r") // "or"
    }

    @Test func edgeOfAKeyCanGoToALikelierNeighbour() {
        // Just inside r's left edge, after "th": still an e.
        #expect(key(CGPoint(x: r.minX + 3, y: r.midY), after: "h") == "e")
    }

    @Test func numberRowDoesNotSwallowAHighTapMidWord() {
        // Between 3 and e (the "th3" typo): an e after "th", a 3 after "2".
        let between = CGPoint(x: e.midX, y: e.minY - gapY / 2)
        #expect(key(between, after: "h") == "e")
        #expect(key(between, after: "2") == "3")
    }

    @Test func nonCharacterKeysAreNeverRetargeted() {
        // A tap on the space bar's top edge stays space even though "e" is likely and close.
        let p = CGPoint(x: e.midX, y: rects[6].minY + 1)
        #expect(KeyTargeting.index(at: p, in: rects, characters: chars, previous: "h") == 6)
    }

    @Test func withoutCharactersItIsPlainNearestKey() {
        let p = CGPoint(x: e.maxX + 1, y: e.midY)
        let plain = Array(repeating: Character?.none, count: rects.count)
        #expect(KeyTargeting.index(at: p, in: rects, characters: plain, previous: "h") ==
                KeyHitResolver.index(at: p, in: rects))
    }
}
