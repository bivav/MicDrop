import AudioToolbox
import DictationCore
import UIKit
import XCTest

/// The sound of the mic drop is the Mac's, with the bounce where Mochi bounces on the phone.
@MainActor final class ThudTests: XCTestCase {
    private let drop = MochiDrop(from: CGPoint(x: 364, y: 20), floor: CGPoint(x: 236, y: 252))

    func testItKnocksWhenMochiLandsAndBounces() {
        let samples = Thud.wave(again: drop.again).dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }.map { abs(Int($0)) }
        func loudest(from start: Double) -> Int { samples.dropFirst(Int(start * 44_100)).prefix(2_000).max() ?? 0 }
        XCTAssertGreaterThan(loudest(from: 0), 6_000)
        XCTAssertGreaterThan(loudest(from: drop.again), 2 * loudest(from: drop.again - 0.05))
        XCTAssertLessThan(samples.max() ?? 0, 32_000)
        XCTAssertLessThan(samples.last ?? 0, 60, "It ends without a click")
    }

    func testItSoundsOnceForEachDrop() {
        let host = PretendHost(PretendBox()), model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        model.host = host
        var sounds = 0
        model.playThud = { sounds += 1 }
        XCTAssertGreaterThan(drop.hits.count, 1)
        for hit in drop.hits { model.thud(hit.power) }
        XCTAssertEqual(sounds, 1)
        host.hasFullAccess = false
        for hit in drop.hits { model.thud(hit.power) }
        XCTAssertEqual(sounds, 1, "Without Full Access a keyboard makes no sound")
    }

    /// The phone takes the file, and plays all of it: also the second one, when the bounce comes at another time.
    func testThePhonePlaysIt() async throws {
        for again in [drop.again, drop.again + 0.05, drop.again] {
            await Thud.prepare(again: again)
            let length = await length(of: try XCTUnwrap(Thud.made?.id))
            XCTAssertGreaterThan(length, .milliseconds(300))
        }
    }

    private func length(of sound: SystemSoundID) async -> Duration {
        let start = ContinuousClock.now
        await withCheckedContinuation { done in AudioServicesPlaySystemSoundWithCompletion(sound) { @Sendable in done.resume() } }
        return ContinuousClock.now - start
    }
}
