import XCTest

/// The mic drop on the keyboard: from the mic onto the lowest row of keys.
final class MochiDropTests: XCTestCase {
    private let from = MochiSeat.place(in: 402), floor = CGPoint(x: 241, y: 236)
    private var drop: MochiDrop { MochiDrop(from: from, floor: floor) }

    func testStartsAtTheMicAndEndsOnTheKeys() {
        XCTAssertTrue(drop.at(0).place == from)
        XCTAssertTrue(drop.at(drop.end + 1).place == floor)
        XCTAssertTrue(drop.at(drop.end + 1).lean == MochiDrop.lying)
    }

    func testEachBounceIsLowerThanTheOneBefore() {
        let hits = drop.hits
        XCTAssertTrue(hits.count >= 3)
        let tops = zip(hits, hits.dropFirst()).map { drop.at(($0.time + $1.time) / 2).place.y }
        XCTAssertTrue(tops == tops.sorted())
        XCTAssertTrue(hits.map(\.power) == hits.map(\.power).sorted(by: >))
        for hit in hits { XCTAssertTrue(abs(drop.at(hit.time).place.y - floor.y) < 0.01) }
    }

    /// iOS cuts off what is above the keyboard, so there is room for its head, 13 from the middle. Nothing falls out below.
    func testNeverLeavesTheKeyboard() {
        for step in 0...120 {
            let place = drop.at(Double(step) / 60).place
            XCTAssertTrue(place.y >= 14 && place.y <= floor.y + 0.01)
            XCTAssertTrue(place.x >= floor.x - 0.01 && place.x <= from.x + 0.01)
        }
    }

    func testIsOverBeforeTheTextIsThere() { XCTAssertTrue(drop.end < 1.3) }

    /// Into its button: nothing of it is there at first, and it sits before anybody has said a word.
    func testItComesInFromAbove() {
        let path = MochiDrop(from: CGPoint(x: from.x, y: -3 * MochiSeat.size), floor: from, hop: 0, leans: (0.2, MochiSeat.lean))
        XCTAssertLessThan(path.at(0).place.y + 2.7 * MochiSeat.size, 0)
        XCTAssertTrue(path.at(path.end + 1).place == from)
        XCTAssertEqual(path.at(path.end + 1).lean, MochiSeat.lean)
        XCTAssertLessThan(path.end, 0.5)
        for step in 0...60 { XCTAssertLessThanOrEqual(path.at(Double(step) / 60).place.y, from.y + 0.01) }
    }
}
