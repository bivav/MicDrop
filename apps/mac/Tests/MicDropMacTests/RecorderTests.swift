import Foundation
import Testing
@testable import MicDropMac

/// The microphone goes away while the user talks: AirPods die, or a cable is pulled out.
struct RecorderTests {
    /// Says 0 seconds once it has stopped, as Apple's does.
    private final class PretendMicrophone: Microphone, @unchecked Sendable {
        private let lock = NSLock()
        private var began: Date? = nil
        private var tell: (@Sendable () -> Void)?
        var peak: Float = -10
        var isRecording: Bool { lock.withLock { began != nil } }
        var currentTime: TimeInterval { lock.withLock { began.map { Date().timeIntervalSince($0) } ?? 0 } }
        var level: Float { -20 }
        func record() -> Bool { lock.withLock { began = Date() }; return true }
        func stop() { lock.withLock { began = nil } }
        func updateMeters() {}
        func onEnd(_ tell: @escaping @Sendable () -> Void) { lock.withLock { self.tell = tell } }

        func goAway(saysSo: Bool) {
            let tell = lock.withLock { began = nil; return self.tell }
            if saysSo { tell?() }
        }
    }

    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-test.aac")

    @Test(arguments: [true, false]) @MainActor func whatWasSaidIsKept(saysSo: Bool) async throws {
        let microphone = PretendMicrophone(), recorder = Recorder { _ in microphone }
        var ends = 0
        let ok = await withCheckedContinuation { done in recorder.start(into: file, ended: { ends += 1 }) { done.resume(returning: $0) } }
        #expect(ok)
        try await Task.sleep(for: .milliseconds(600))
        microphone.goAway(saysSo: saysSo)
        try await Task.sleep(for: .milliseconds(200))
        #expect(ends == 1) // so the talking ends right away
        let clip = try #require(await withCheckedContinuation { done in recorder.stop { done.resume(returning: $0) } })
        #expect(clip.seconds > 0.45 && clip.seconds < 1)
        #expect(clip.peak == -10)
    }

    @Test @MainActor func stoppingItIsNoSurprise() async throws {
        let microphone = PretendMicrophone(), recorder = Recorder { _ in microphone }
        var ends = 0
        _ = await withCheckedContinuation { done in recorder.start(into: file, ended: { ends += 1 }) { done.resume(returning: $0) } }
        try await Task.sleep(for: .milliseconds(400))
        let clip = try #require(await withCheckedContinuation { done in recorder.stop { done.resume(returning: $0) } })
        microphone.goAway(saysSo: true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(ends == 0 && clip.seconds > 0.3)
    }
}
