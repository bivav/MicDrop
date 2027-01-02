import Foundation
import Testing
@testable import DictationCore

struct WhistleFinderTests {
    private func whistles(_ sure: [Double], loud: Float = -20) -> Int {
        var finder = WhistleFinder(), count = 0
        for (tick, whistle) in ([Double](repeating: 0.01, count: 10) + sure + [Double](repeating: 0.01, count: 10)).enumerated() {
            if finder.hear(whistle, whistle > 0.3 ? loud : -45, at: Double(tick) * 0.1) { count += 1 }
        }
        return count
    }

    @Test func aWhistleIsNoticedOnce() {
        #expect(whistles([0.4, 0.95, 1, 1, 0.99, 0.5]) == 1)
        #expect(whistles([0.46, 0.88, 0.61, 0.89, 0.6]) == 1) // a short one
        #expect(whistles([0.9, 1, 1, 0.2, 0.1, 0.8, 1, 1, 0.4]) == 1)                                  // a tune
        #expect(whistles([0.9, 1, 1] + [Double](repeating: 0.05, count: 12) + [0.8, 1, 1]) == 2) // one, and another one
    }

    /// What the classifier told about somebody who whistled eleven times, about a second apart.
    @Test func everyWhistleInARowCounts() {
        let told = [4, 0, 0, 2, 3, 32, 99, 99, 99, 99, 99, 8, 5, 3, 2, 82, 99, 99, 99, 99, 97, 14, 14, 9, 88, 99, 99, 99, 99, 39, 8, 3, 2, 1, 1,
                    51, 99, 99, 99, 96, 44, 5, 3, 1, 3, 87, 99, 99, 99, 97, 83, 39, 11, 4, 2, 38, 99, 99, 99, 99, 98, 13, 5, 3, 1,
                    31, 97, 99, 99, 99, 42, 3, 3, 10, 79, 99, 99, 99, 82, 14, 4, 3, 2, 84, 99, 99, 99, 99, 52, 6, 3, 4,
                    84, 98, 99, 99, 91, 11, 2, 2, 3, 54, 99, 99, 99, 99, 50, 22, 3, 2, 1, 3]
        #expect(whistles(told.map { Double($0) / 100 }) == 11)
    }

    @Test func whatOnlySoundsLikeOneIsNot() {
        #expect(whistles([0.6, 0.75, 0.78, 0.72, 0.6]) == 0) // a phone that rings
        #expect(whistles([0.2, 0.97, 0.3]) == 0)            // sure only once
        #expect(whistles([0.95, 1, 1, 0.9], loud: -44) == 0) // as soft as the room
    }

    /// The real classifier of Apple, with a tone like a whistle, and with a hum.
    @Test func appleKnowsWhistles() async {
        let whistle = await surest { sin(2 * .pi * 1500 * $0 + 12 * sin(2 * .pi * 3 * $0)) }
        #expect(whistle.whistle > 0.9 && whistle.speech < 0.45 && whistle.level > -20)
        #expect(await surest { sin(2 * .pi * 100 * $0) }.whistle < 0.5)
    }

    /// Two seconds of it, as fast as it can be heard, and the moment that sounded most like a whistle.
    private func surest(_ sound: (Double) -> Double) async -> Heard {
        let samples = (0..<48_000).map { Int16(9000 * sound(Double($0) / Double(LiveSession.rate))) }
        let (moments, tell) = AsyncStream.makeStream(of: Heard.self)
        let ear = SoundEar { tell.yield($0); if $0.at > 1.7 { tell.finish() } }
        for piece in 0..<20 { ear.hear(samples[piece * 2400..<(piece + 1) * 2400].withUnsafeBytes { Data($0) }) }
        var best = Heard()
        for await heard in moments where heard.whistle > best.whistle { best = heard }
        return best
    }
}
