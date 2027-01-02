import Foundation
import Testing
@testable import DictationCore

/// What is said without a tap, while it is still a file of raw sound.
struct SaidSoundTests {
    private func sound(seconds: Double) -> Data {
        (0..<Int(seconds * Double(LiveSession.rate))).map { Int16(8000 * sin(2 * .pi * 440 * Double($0) / Double(LiveSession.rate))) }.withUnsafeBytes { Data($0) }
    }

    @Test func theLengthIsPutIn() {
        let closed = SaidSound.closed(SaidSound.header + sound(seconds: 1))
        func number(at place: Int) -> UInt32 { closed[place..<place + 4].enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) } }
        #expect(number(at: 4) == UInt32(closed.count - 8))
        #expect(number(at: 40) == UInt32(closed.count - 44) && closed.count == 44 + 48_000)
        #expect(SaidSound.closed(Data("AUDIO".utf8)) == Data("AUDIO".utf8)) // nothing of ours
        #expect(SaidSound.closed(Data()) == Data())
    }

    @Test func itIsMadeSmall() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("said-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        try (SaidSound.header + sound(seconds: 10)).write(to: file)
        let small = try #require(SaidSound.small(file))
        #expect(small.mimeType == "audio/mp4")
        #expect(small.sound.count > 20_000 && small.sound.count < 90_000) // 480,000 before
        #expect(small.sound.dropFirst(4).prefix(4) == Data("ftyp".utf8))
        try Data("AUDIO".utf8).write(to: file)
        #expect(SaidSound.small(file) == nil)
    }
}
