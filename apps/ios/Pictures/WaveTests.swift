import XCTest

/// How far the wave moves for a voice. Nobody knows how loud it arrives: that depends on the microphone, on what iOS does with
/// it, and on how far away the mouth is. So a voice is what stands out from the room.
@MainActor final class WaveTests: XCTestCase {
    /// Ten levels a second, in dB: the room, words with short gaps between them, and the room again.
    private func strengths(room: Float, voice: Float, startsAtOnce: Bool = false) -> (before: [Float], words: [Float], after: [Float]) {
        var meter = VoiceMeter()
        func say(_ levels: [Float]) -> [Float] { levels.map { meter.strength(of: pow(10, $0 / 20)) } }
        let quiet = (0..<20).map { room + [0, 2, -1, 1, 3, -2][$0 % 6] }
        let words = (0..<40).map { $0 % 5 == 4 ? room + 3 : voice + [0, -4, 2, -7][$0 % 4] }
        return (startsAtOnce ? [] : say(quiet), say(words), say(quiet + quiet))
    }

    private func middle(_ all: [Float]) -> Float { all.sorted()[all.count / 2] }

    func testItMovesForASoftVoiceAsForALoudOne() {
        for (room, voice) in [(-68, -48), (-60, -42), (-50, -30), (-45, -18)] as [(Float, Float)] {
            let words = strengths(room: room, voice: voice).words
            XCTAssertGreaterThan(middle(words), 0.35, "room \(room), voice \(voice)")
            XCTAssertGreaterThan(words.max() ?? 0, 0.6, "room \(room), voice \(voice)")
        }
    }

    /// Somebody speaks as soon as it listens, before there was any silence.
    func testItMovesWhenSomebodySpeaksAtOnce() {
        for (room, voice) in [(-60, -42), (-45, -18)] as [(Float, Float)] {
            XCTAssertGreaterThan(middle(strengths(room: room, voice: voice, startsAtOnce: true).words), 0.35, "room \(room), voice \(voice)")
        }
    }

    /// "When I don't say anything, it still vibrates."
    func testItRestsWhileNobodySpeaks() {
        for (room, voice) in [(-80, -40), (-60, -42), (-50, -30), (-38, -14)] as [(Float, Float)] {
            let (before, _, after) = strengths(room: room, voice: voice)
            XCTAssertLessThan(before.max() ?? 0, 0.1, "room \(room)")
            XCTAssertLessThan(after.max() ?? 0, 0.1, "room \(room)")
        }
    }

    /// The first levels are 0, before the microphone gave anything. That isn't how quiet the room is.
    func testItRestsInANoisyRoomThatBeganWithNothing() {
        var meter = VoiceMeter()
        for _ in 0..<2 { XCTAssertEqual(meter.strength(of: 0), 0) }
        let room = (0..<20).map { meter.strength(of: pow(10, (-38 + [0, 2, -1, 1, 3, -2][$0 % 6]) / 20)) }
        XCTAssertLessThan(room.max() ?? 1, 0.1)
    }

    func testNothingAtAllIsSilence() {
        var meter = VoiceMeter()
        XCTAssertEqual(meter.strength(of: 0), 0)
    }
}
