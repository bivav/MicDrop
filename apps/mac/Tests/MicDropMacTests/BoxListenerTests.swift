import AppKit
import DictationCore
import Foundation
import Testing
@testable import MicDropMac

struct PauseFinderTests {
    /// Ten answers a second, as `SpeechEar` gives them: a part lasts so many seconds, sounds so much like speech, and is so loud.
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

    /// The real classifier of macOS, with a tone like a whistle, and with a hum.
    @Test func macOSKnowsWhistles() async {
        @MainActor func loudest(_ sound: @escaping (Double) -> Double) async -> (Heard, Heard) {
            let ear = SpeechEar(source: Tone(sound))
            var speech = Heard(), whistle = Heard()
            ear.listen(for: .whistle) { if $0.whistle > whistle.whistle { whistle = $0 }; if $0.speech > speech.speech { speech = $0 } }
            for _ in 0..<100 where whistle.whistle < 0.9 { try? await Task.sleep(for: .milliseconds(20)) }
            ear.stop(.whistle)
            return (speech, whistle)
        }
        let whistle = await loudest { sin(2 * .pi * 1500 * $0 + 12 * sin(2 * .pi * 3 * $0)) }
        #expect(whistle.1.whistle > 0.9 && whistle.0.speech < 0.45 && whistle.1.level > -20)
        let hum = await loudest { sin(2 * .pi * 100 * $0) }
        #expect(hum.1.whistle < 0.5)
    }

    /// Two seconds of it, as fast as it can be heard.
    private final class Tone: SoundSource, @unchecked Sendable {
        private let sound: (Double) -> Double
        init(_ sound: @escaping (Double) -> Double) { self.sound = sound }
        func start(_ onSound: @escaping @Sendable (Data) -> Void) {
            let samples = (0..<48_000).map { Int16(9000 * sound(Double($0) / LiveWords.rate)) }
            for piece in 0..<20 { onSound(samples[piece * 2400..<(piece + 1) * 2400].withUnsafeBytes { Data($0) }) }
        }
        func stop(_ done: (@Sendable () -> Void)?) { done?() }
    }
}

@MainActor
struct SpeechEarTests {
    /// Gives nothing until it is opened for the third time, like a microphone that was just unplugged.
    private final class Broken: SoundSource, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var opened: Int { lock.withLock { count } }
        func start(_ onSound: @escaping @Sendable (Data) -> Void) {
            guard lock.withLock({ count += 1; return count }) > 2 else { return }
            for _ in 0..<10 { onSound(Data(count: 4800)) }
        }
        func stop(_ done: (@Sendable () -> Void)?) { done?() }
    }

    @Test func aSilentMicrophoneIsOpenedAgain() async {
        let source = Broken(), ear = SpeechEar(source: source, silence: 0.4)
        var answers = 0
        ear.listen(for: .words) { _ in answers += 1 }
        for _ in 0..<150 where answers == 0 { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(answers > 0 && source.opened == 3)
        ear.stop(.words)
        let opened = source.opened
        try? await Task.sleep(for: .seconds(0.7))
        #expect(source.opened == opened) // off is off
    }
}

@MainActor
struct BoxListenerTests {
    /// A room in which somebody talks, or not.
    private final class Room: @unchecked Sendable {
        private let lock = NSLock()
        private var isLoud = false
        private var open: [Mic] = []
        private var most = 0
        var talks: Bool { get { lock.withLock { isLoud } } set { lock.withLock { isLoud = newValue } } }
        /// The most microphones that listened at the same time.
        var together: Int { lock.withLock { most } }
        var current: Mic? { lock.withLock { open.last } }
        func opened(_ mic: Mic) { lock.withLock { open.append(mic); most = max(most, open.count) } }
        func closed(_ mic: Mic) { lock.withLock { open.removeAll { $0 === mic } } }
    }

    private final class Mic: Microphone, @unchecked Sendable {
        private let file: URL, room: Room, lock = NSLock()
        private var began: Date?
        private var tell: (@Sendable () -> Void)?
        init(_ file: URL, _ room: Room) { self.file = file; self.room = room }
        var isRecording: Bool { lock.withLock { began != nil } }
        var currentTime: TimeInterval { lock.withLock { began.map { Date().timeIntervalSince($0) } ?? 0 } }
        var level: Float { room.talks ? -20 : -62 }
        var peak: Float { level + 6 }
        func updateMeters() {}
        func record() -> Bool { try? Data(repeating: 1, count: 900).write(to: file); lock.withLock { began = Date() }; room.opened(self); return true }
        func stop() { lock.withLock { began = nil }; room.closed(self) }
        func onEnd(_ tell: @escaping @Sendable () -> Void) { lock.withLock { self.tell = tell } }
        func goAway() { let tell = lock.withLock { began = nil; return self.tell }; room.closed(self); tell?() }
    }

    /// Hears at once whether somebody talks.
    private final class Ear: Listening {
        let room: Room
        private var timers: [Sought: Timer] = [:]
        var isOn: Bool { !timers.isEmpty }
        init(_ room: Room) { self.room = room }
        func pass(to sink: (@Sendable (Data) -> Void)?) {}
        func listen(for what: Sought, _ hear: @escaping (Heard) -> Void) {
            let room = room
            timers[what] = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                let heard = Heard(speech: room.talks ? 0.8 : 0.2, level: room.talks ? .random(in: -30...(-16)) : -62, at: ProcessInfo.processInfo.systemUptime)
                MainActor.assumeIsolated { hear(heard) }
            }
        }
        func stop(_ what: Sought) { timers.removeValue(forKey: what)?.invalidate() }
    }

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-test-\(UUID().uuidString)")
    private let room: Room
    private let ear: Ear
    init() { room = Room(); ear = Ear(room) }
    private let box = Place(app: 9, focus: AXUIElementCreateApplication(1), isBox: true, editable: .yes, label: "Message to Sam")

    private final class Told { var said: [(record: DictationRecord, place: Task<Place?, Never>, wasCut: Bool)] = []; var states: [BoxListener.State] = []; var troubles: [String] = [] }

    private func listener(fresh: TimeInterval = 30) -> (BoxListener, HistoryStore, Told) {
        let room = room, box = box, ear = ear, history = HistoryStore(directory: folder.appendingPathComponent("History")), heard = Told()
        let listener = BoxListener(recorder: Recorder { Mic($0, room) }, ear: ear, history: history, folder: folder.appendingPathComponent("Listening"), fresh: fresh)
        listener.isInCall = { false }
        listener.find = { _ in box }
        listener.onSaid = { heard.said.append(($0.record, $0.place, $1)) }
        listener.onChange = { heard.states.append($0) }
        listener.onTrouble = { heard.troubles.append($0) }
        return (listener, history, heard)
    }

    private func wait(_ seconds: Double = 4, for done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if done() { return true }; try? await Task.sleep(for: .milliseconds(20)) }
        return done()
    }

    private var left: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Listening").path)) ?? [] }

    @Test func aPauseHandsOnWhatWasSaid() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, history, heard) = listener()
        listener.listen(in: box)
        #expect(await wait { listener.state == .quiet })
        #expect(history.all().isEmpty) // nobody talks, so there is nothing to keep
        room.talks = true
        #expect(await wait { listener.state == .talking })
        #expect(history.all().map(\.status) == [.recording]) // safe from the first word on
        let size = try history.audioURL(for: history.all()[0].id).resourceValues(forKeys: [.fileSizeKey]).fileSize
        #expect(size == 900)
        room.talks = false
        let quiet = Date()
        #expect(await wait { heard.said.count == 1 })
        #expect(abs(Date().timeIntervalSince(quiet) - 1) < 0.4)
        #expect(listener.state == .quiet && history.all().map(\.status) == [.pending] && !heard.said[0].wasCut)
        #expect(await heard.said[0].place.value?.label == "Message to Sam")
        #expect(room.together == 2) // the next one listens before this one ends
        room.talks = true
        #expect(await wait { listener.state == .talking })
        room.talks = false
        #expect(await wait { heard.said.count == 2 })
        #expect(history.all().count == 2 && left.count == 1)
        listener.stop()
        #expect(await wait { left.isEmpty })
        #expect(heard.said.count == 2 && room.current == nil && !ear.isOn && heard.troubles.isEmpty)
    }

    /// It goes on listening, but a long quiet isn't sent along with the first word.
    @Test func nobodyTalksSoNothingIsKept() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, history, heard) = listener(fresh: 0.4)
        listener.listen(in: box)
        _ = await wait { listener.state == .quiet }
        let first = room.current
        try? await Task.sleep(for: .seconds(1.6))
        #expect(heard.states == [.opening, .quiet] && left.count == 1 && room.current != nil && room.current !== first)
        #expect(history.all().isEmpty && heard.said.isEmpty)
        room.talks = true
        #expect(await wait { listener.state == .talking })
        room.talks = false
        #expect(await wait { heard.said.count == 1 })
        listener.stop()
        #expect(await wait { left.isEmpty && room.current == nil })
    }

    @Test func intoAnotherBoxTheMicrophoneStaysOn() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, _, heard) = listener()
        listener.listen(in: box)
        _ = await wait { listener.state == .quiet }
        listener.move(to: box)
        room.talks = true
        _ = await wait { listener.state == .talking }
        listener.move(to: box) // the same one: nothing happens
        #expect(listener.state == .talking && heard.said.isEmpty)
        room.talks = false
        var other = box
        other.label = "Message to Kim"
        listener.move(to: other)
        #expect(await wait(0.6) { heard.said.count == 1 })
        #expect(await heard.said[0].place.value?.label == "Message to Sam")
        #expect(listener.state == .quiet && !heard.states.contains(.off))
        listener.stop()
    }

    @Test func whoeverTypesIsNotTalkingToTheBox() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, _, heard) = listener()
        listener.listen(in: box)
        _ = await wait { listener.state == .quiet }
        room.talks = true
        _ = await wait { listener.state == .talking }
        listener.rest()
        #expect(await wait(0.6) { heard.said.count == 1 }) // what was said until then
        for _ in 0..<8 { listener.rest(); try? await Task.sleep(for: .milliseconds(100)) }
        #expect(listener.state == .quiet && heard.said.count == 1)
        #expect(await wait(3) { listener.state == .talking }) // a while after the last letter
        listener.stop(dropping: true)
    }

    @Test func leavingTheBoxKeepsWhatWasSaid() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, history, heard) = listener()
        listener.listen(in: box)
        _ = await wait { listener.state == .quiet }
        room.talks = true
        _ = await wait { listener.state == .talking }
        listener.stop()
        #expect(listener.state == .off)
        #expect(await wait { heard.said.count == 1 })
        #expect(history.all().map(\.status) == [.pending] && left.isEmpty)
    }

    @Test func escDropsIt() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, history, heard) = listener()
        listener.listen(in: box)
        _ = await wait { listener.state == .quiet }
        room.talks = true
        _ = await wait { listener.state == .talking }
        listener.stop(dropping: true)
        #expect(await wait { left.isEmpty && room.current == nil })
        #expect(history.all().isEmpty && heard.said.isEmpty)
    }

    @Test func theMicrophoneGoesAway() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, history, heard) = listener()
        listener.listen(in: box)
        _ = await wait { listener.state == .quiet }
        room.talks = true
        _ = await wait { listener.state == .talking }
        room.current?.goAway()
        #expect(await wait { heard.said.count == 1 })
        #expect(heard.said[0].wasCut && listener.state == .off && history.all().map(\.status) == [.pending])
    }

    /// For a whistle: what was said until then goes along.
    @Test func itDoesNotAlwaysWaitForThePause() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, history, heard) = listener()
        var done = 0
        listener.finish { done += 1 }
        #expect(done == 1) // nothing to wait for
        listener.listen(in: box)
        _ = await wait { listener.state == .quiet }
        room.talks = true
        _ = await wait { listener.state == .talking }
        room.talks = false
        listener.finish { done += heard.said.count } // handed on before
        #expect(await wait(0.6) { done == 2 })
        #expect(listener.state == .quiet && history.all().map(\.status) == [.pending])
        try? await Task.sleep(for: .seconds(1.2))
        #expect(heard.said.count == 1)
        listener.stop()
    }

    @Test func notInACall() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (listener, history, heard) = listener()
        listener.isInCall = { true }
        listener.listen(in: box)
        #expect(listener.state == .off)
        listener.isInCall = { false }
        listener.listen(in: box)
        _ = await wait { listener.state == .quiet }
        room.talks = true
        _ = await wait { listener.state == .talking }
        listener.isInCall = { true } // it began meanwhile
        room.talks = false
        #expect(await wait { listener.state == .off })
        #expect(await wait { left.isEmpty })
        #expect(history.all().isEmpty && heard.said.isEmpty)
    }

    /// As after a tap: nobody would know that it still listens.
    @Test func itStopsWhenMochiCannotBeShown() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-unseen-\(UUID().uuidString)"), room = Room()
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = AppController(test: TestSetup(folder: folder, audio: folder, server: nil, fakeKey: SelfTest.FakeKey(), ear: Recorder { Mic($0, room) }, sound: Silence(),
                                                run: { _ in }))
        app.ear.onChange = { _ in } // no Mochi on the screen of whoever runs this
        #expect(!app.isBusy)
        app.ear.listen(in: Place(app: 1))
        for _ in 0..<100 where app.ear.state != .quiet { try await Task.sleep(for: .milliseconds(20)) }
        #expect(app.ear.state == .quiet && app.isBusy) // it doesn't start again now
        app.pointer.onUnseen()
        #expect(!app.ear.isOn && !app.isBusy && app.isUnseen)
    }

    private final class Silence: SoundSource, @unchecked Sendable {
        func start(_ onSound: @escaping @Sendable (Data) -> Void) {}
        func stop(_ done: (@Sendable () -> Void)?) { done?() }
    }
}

@MainActor
struct BoxWatcherTests {
    /// Every number is another box.
    private func box(_ editable: Material.Editable = .yes, password: Bool = false, app: pid_t = 9, _ number: pid_t = 1, label: String = "Message") -> Place {
        Place(app: app, focus: AXUIElementCreateApplication(number), isBox: true, isPassword: password, editable: editable, label: label)
    }

    @Test func onlyBoxesToWriteIn() {
        #expect(CursorTrack.counts(box()))
        #expect(!CursorTrack.counts(box(password: true)))
        #expect(!CursorTrack.counts(box(.no)) && !CursorTrack.counts(box(.unknown))) // a Terminal, or an app that doesn't say
        #expect(!CursorTrack.counts(Place(app: 9)))
    }

    /// Whether it is a box to listen in, once the app has told this.
    private func sees(_ track: inout CursorTrack, _ place: Place, _ click: CursorTrack.Click = .none) -> Bool {
        track.see(place, click)
        return track.box != nil
    }

    @Test func aBoxCountsAsLongAsItHasTheCursor() {
        var track = CursorTrack()
        #expect(!sees(&track, Place(app: 9)))
        #expect(sees(&track, box()) && sees(&track, box()) && sees(&track, box(), .inside))
        #expect(sees(&track, box(.yes, 2)))                                                 // straight into another one
        #expect(sees(&track, Place(app: 9)) && sees(&track, Place(app: 9)))                 // the page draws itself again
        #expect(sees(&track, box(.yes, 2)) && sees(&track, box(.unknown, 2)) && sees(&track, box(.yes, 2))) // one unclear answer
        for _ in 0..<2 { track.see(Place(app: 9)) }
        #expect(!sees(&track, Place(app: 9)))
        #expect(sees(&track, box(.yes, 2)))
        #expect(!sees(&track, Place(app: 8)))                                               // another app in front, which has none
        #expect(sees(&track, box(app: 7)))
    }

    /// Many apps leave the cursor in the box then.
    @Test func aClickSomewhereElseEndsIt() {
        var track = CursorTrack()
        track.see(box())
        #expect(!sees(&track, box(), .outside) && !sees(&track, box()))
        track.types()
        #expect(sees(&track, box()))
        #expect(!sees(&track, box(), .outside) && sees(&track, box(), .inside))
        // The click opened another chat, in an app that has one box for all of them
        track.see(box(), .outside)
        #expect(sees(&track, box(label: "Message to Sam")) && track.box?.label == "Message to Sam")
        // Or it went to another app and back
        track.see(box(label: "Message to Sam"), .outside)
        track.see(Place(app: 8))
        #expect(sees(&track, box(label: "Message to Sam")))
    }

    /// In many chats the address of the page changes with the first message, and the box stays the same.
    @Test func theLabelIsAlwaysTheOneItHasNow() {
        var track = CursorTrack()
        track.see(box(label: "new"))
        track.see(box(label: "chat/1"))
        #expect(track.box?.landing(now: box(label: "chat/1")) == .type)
    }

    private func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], ours: Bool = false) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
        event.flags = flags
        if ours { event.setIntegerValueField(.eventSourceUserData, value: Typer.mark) }
        return event
    }

    @Test func whichKeysAreTyping() {
        #expect(BoxWatcher.isTyping(key(0)) && BoxWatcher.isTyping(key(0, .maskShift)) && BoxWatcher.isTyping(key(49)))
        #expect(!BoxWatcher.isTyping(key(36)) && !BoxWatcher.isTyping(key(51)) && !BoxWatcher.isTyping(key(53))) // Return, Delete, Esc
        #expect(!BoxWatcher.isTyping(key(123)) && !BoxWatcher.isTyping(key(119)))            // an arrow, End
        #expect(!BoxWatcher.isTyping(key(9, .maskCommand)) && !BoxWatcher.isTyping(key(0, ours: true))) // ⌘V, and our own
    }

    /// Esc belongs to the app in front, unless somebody is talking.
    @Test func escIsOnlyTakenWhileSomebodyTalks() async throws {
        let watcher = KeyWatcher()
        var dropped = 0
        #expect(!watcher.handle(.keyDown, key(53)))
        watcher.onEsc = { dropped += 1 }
        #expect(watcher.handle(.keyDown, key(53)) && watcher.handle(.keyUp, key(53)))
        try await Task.sleep(for: .milliseconds(50))
        #expect(dropped == 1)
        watcher.onEsc = nil
        #expect(!watcher.handle(.keyDown, key(53)))
    }

    @Test func itIsOffUntilItIsTurnedOn() throws {
        let name = "micdrop-test-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ChoiceStore(defaults: defaults)
        #expect(!store.listensInBoxes && !store.whistleSends)
        store.listensInBoxes = true
        #expect(ChoiceStore(defaults: defaults).listensInBoxes && !ChoiceStore(defaults: defaults).whistleSends)
        store.whistleSends = true
        #expect(ChoiceStore(defaults: defaults).whistleSends)
    }

    /// Not forgotten in the next box, the next app or after a restart. The switch in the card starts anew.
    @Test func onceDroppedItStaysAway() throws {
        let name = "micdrop-test-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ChoiceStore(defaults: defaults)
        store.listensInBoxes = true
        #expect(!store.isDropped)
        store.isDropped = true
        #expect(ChoiceStore(defaults: defaults).isDropped)
        store.listensInBoxes = false; store.listensInBoxes = true
        #expect(!store.isDropped && !ChoiceStore(defaults: defaults).isDropped)
    }
}
