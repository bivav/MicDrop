import Foundation
import Testing
@testable import DictationCore

struct PauseFinderTests {
    /// Ten answers a second, as `SoundEar` gives them: a part lasts so many seconds, sounds so much like speech, and is so loud.
    private func moments(_ parts: [(seconds: Double, speech: Double, level: Float)], swing: Float = 3) -> [(PauseFinder.Moment, at: Double)] {
        var finder = PauseFinder(), found: [(PauseFinder.Moment, at: Double)] = [], tick = 0, end = 0.0
        for part in parts {
            end += part.seconds
            while Double(tick) * 0.1 < end - 0.001 {
                let now = Double(tick) * 0.1, moment = finder.hear(part.speech, part.level + (tick % 3 == 0 ? swing : -swing), at: now)
                if moment != .nothing { found.append((moment, now)) }
                tick += 1
            }
        }
        return found
    }

    @Test func aPauseOfASecondEndsIt() {
        let found = moments([(1, 0.2, -45), (2, 0.8, -22), (2, 0.2, -45)])
        #expect(found.map(\.0) == [.voice, .pause])
        #expect(abs(found[0].at - 1.1) < 0.11 && abs(found[1].at - 3.95) < 0.11)
    }

    @Test func aBreathDoesNot() {
        #expect(moments([(1, 0.2, -45), (1, 0.8, -22), (0.5, 0.2, -45), (1, 0.8, -22), (2, 0.2, -45)]).map(\.0) == [.voice, .pause])
    }

    @Test func itGoesOnAfterwards() {
        #expect(moments([(1, 0.2, -45), (1, 0.8, -22), (2, 0.2, -45), (1, 0.8, -22), (2, 0.2, -45)]).map(\.0) == [.voice, .pause, .voice, .pause])
    }

    /// In a room with an echo a voice is as steady as a fan, so how loud it is doesn't tell.
    @Test func aSteadyVoiceIsAVoice() {
        #expect(moments([(1, 0.2, -39), (3, 0.8, -21), (2, 0.2, -39)], swing: 1).map(\.0) == [.voice, .pause])
    }

    /// What the microphone of a MacBook told in a real room: one sentence through a loudspeaker, over at 4.6 seconds.
    @Test func aRealRoom() {
        let levels: [Float] = [-46, -47, -46, -47, -47, -45, -47, -47, -48, -47, -47, -41, -29, -30, -41, -27, -26, -32, -30, -36, -29, -31, -29, -28, -35, -31, -40, -32, -32, -30, -32, -32, -32, -31, -34, -31, -29, -28, -32, -37, -46, -47, -47, -46, -47, -46, -47, -48, -47, -47, -46, -47, -46, -46, -46, -46, -47]
        let speech = [22, 26, 23, 18, 26, 14, 16, 13, 18, 25, 27, 27, 36, 55, 73, 83, 77, 83, 90, 80, 82, 90, 84, 81, 80, 77, 81, 74, 82, 73, 84, 84, 77, 71, 64, 59, 84, 84, 75, 82, 70, 67, 60, 26, 31, 26, 20, 26, 29, 24, 17, 16, 29, 24, 30, 33, 30]
        var finder = PauseFinder(), found: [String] = []
        for (tick, level) in levels.enumerated() {
            let moment = finder.hear(Double(speech[tick]) / 100, level, at: Double(tick + 6) * 0.1)
            if moment != .nothing { found.append("\(moment) \(tick + 6)") }
        }
        #expect(found == ["voice 20", "pause 55"])
    }

    @Test func otherSoundsAreNoVoice() {
        #expect(moments([(1, 0.2, -45), (5, 0.15, -20), (1, 0.2, -45)]).isEmpty)              // a fan, keys, music
        #expect(moments([(3, 0.2, -39), (0.1, 0.72, -39), (3, 0.2, -39)], swing: 1).isEmpty) // unsure for a moment
        // They don't keep a pause from being one
        #expect(moments([(1, 0.2, -45), (2, 0.8, -20), (2, 0.15, -30)]).map(\.0) == [.voice, .pause])
    }

    /// It goes on when the user stops, but it is much softer.
    @Test func aTelevisionInTheBackIsNoReasonToWait() {
        let found = moments([(1, 0.2, -60), (2, 0.8, -18), (6, 0.9, -42)])
        #expect(found.map(\.0) == [.voice, .pause] && found.last!.at < 4.3)
    }

    @Test func talkingFromTheFirstMoment() { #expect(moments([(1.5, 0.8, -22), (2, 0.2, -45)]).map(\.0) == [.voice, .pause]) }

    @Test func aLongSentenceIsNotCut() {
        let parts = (0..<30).flatMap { _ in [(0.9, 0.8, Float(-22)), (0.3, 0.5, Float(-30)), (0.4, 0.25, Float(-44))] }
        #expect(moments([(1, 0.2, -45)] + parts + [(2, 0.2, -45)]).map(\.0) == [.voice, .pause])
    }

    @Test func whatIsWrittenAlreadyDoesNotBeginAgain() {
        var finder = PauseFinder(), found: [PauseFinder.Moment] = []
        for tick in 0..<60 {
            let now = Double(tick) * 0.1
            if tick == 20 { finder.end() }
            let moment = finder.hear(tick < 24 ? 0.8 : 0.2, tick < 20 ? (tick % 3 == 0 ? -20 : -30) : -50, at: now) // half a second is heard at once
            if moment != .nothing { found.append(moment) }
        }
        #expect(found == [.voice])
    }
}
