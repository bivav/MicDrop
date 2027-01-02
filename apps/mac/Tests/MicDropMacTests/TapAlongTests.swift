import AVFoundation
import DictationCore
import Foundation
import Testing
@testable import MicDropMac

/// What is written along after a tap, in a pretend box: nothing here touches the screen, the keyboard or OpenAI.
@MainActor struct TapAlongTests {
    @MainActor final class Box: BoxHands {
        var text = "", cursor = CFRange(location: 0, length: 0), isOurs = true
        private(set) var writes: [String] = []
        nonisolated init() {}

        private func part(_ start: Int, _ length: Int) -> String? {
            let all = Array(text.utf16)
            return start >= 0 && start + length <= all.count ? String(decoding: all[start..<(start + length)], as: UTF16.self) : nil
        }
        private func put(_ new: String) {
            var all = Array(text.utf16)
            all.replaceSubrange(cursor.location..<(cursor.location + cursor.length), with: Array(new.utf16))
            text = String(decoding: all, as: UTF16.self)
            cursor = CFRange(location: cursor.location + new.utf16.count, length: 0)
        }

        func landing(for place: Place) async -> (Place.Landing, needsSpace: Bool) { (isOurs ? .type : .copy, part(cursor.location - 1, 1)?.last.map(Typer.spaceNeeded) ?? false) }
        func holds(_ old: String, in place: Place, patient: Bool) async -> Place? {
            isOurs && cursor.length == 0 && part(cursor.location - old.utf16.count, old.utf16.count) == old ? place : nil
        }
        func holds(_ old: String, at start: Int, in place: Place, patient: Bool) async -> Bool { part(start, old.utf16.count) == old }
        func cursor(in place: Place) async -> CFRange? { isOurs ? cursor : nil }
        func select(_ old: String, at start: Int, in place: Place) async -> Bool {
            guard part(start, old.utf16.count) == old else { return false }
            cursor = CFRange(location: start, length: old.utf16.count)
            return true
        }
        func select(_ range: CFRange, in place: Place) async { cursor = range }
        func isOpen(_ app: pid_t) -> Bool { isOurs }
        func write(_ new: String, in place: Place) { writes.append(new); put(new) }
        func delete() { put("") }
    }

    final class Line: LiveLine, @unchecked Sendable {
        @MainActor var onText: (@MainActor (String) -> Void)?
        @MainActor var all = ""
        func open() {}
        func add(_ sound: Data) {}
        func finish() async -> (text: String, isWhole: Bool) { await (all, true) }
        func close() {}
        @MainActor func say(_ more: String) { all += more; onText?(all) }
    }

    private let box = Box(), line = Line()

    private func writer(isBox: Bool = true, shows: @escaping (String) -> Void = { _ in }, tidy: BoxWriter.Tidy? = nil) -> BoxWriter {
        var place = Place(app: 1)
        place.isBox = isBox
        let there = place
        return BoxWriter(line: line, place: Task { there }, hands: box, english: false, before: { nil }, isFree: { true }, touchedAt: { 0 }, shows: shows, tidy: tidy) { _, _, _ in nil }
    }

    private func wait(_ seconds: Double = 3, for isTrue: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !isTrue() { if Date() > end { return false }; try? await Task.sleep(for: .milliseconds(20)) }
        return true
    }

    @Test func theWordsAreWrittenWhileTheyAreSaid() async {
        box.text = "Hi."; box.cursor.location = 3
        let writer = writer()
        line.say("um so let's ")
        #expect(await wait { box.text == "Hi. um so let's" })
        line.say("meet on Tuesday")
        #expect(await wait { box.text == "Hi. um so let's meet on Tuesday" })
        writer.release()
        #expect(await writer.put("Let's meet on Tuesday."))
        #expect(box.text == "Hi. Let's meet on Tuesday.")
    }

    @Test func atAPauseItIsPutRightAndGoesOn() async {
        var asked: [String] = []
        let writer = writer { said, written in asked.append(said + "|" + written); return said.contains("bring") ? "Let's meet on Wednesday, and bring the plan." : "Let's meet on Wednesday." }
        line.say("um let's meet on Tuesday, no, Wednesday ")
        #expect(await wait(0.6) { box.text.hasPrefix("um let's meet on Tuesday") })
        #expect(asked.isEmpty) // not before the pause
        #expect(await wait { box.text == "Let's meet on Wednesday." })
        try? await Task.sleep(for: .seconds(1.3))
        #expect(asked.count == 1) // once for each pause
        line.say("and bring the plan ")
        #expect(await wait(0.6) { box.text == "Let's meet on Wednesday. and bring the plan" })
        #expect(await wait { box.text == "Let's meet on Wednesday, and bring the plan." })
        #expect(asked.last?.hasSuffix("|Let's meet on Wednesday. and bring the plan") == true)
        writer.leave()
    }

    @Test func withoutTheFixItStaysAsItWasSaid() async {
        let writer = writer()
        line.say("um yes ")
        try? await Task.sleep(for: .seconds(1.6))
        #expect(box.text == "um yes")
        line.say("we can")
        writer.release()
        #expect(await writer.writeRest())
        #expect(box.text == "um yes we can")
    }

    /// The shortcut is pressed while a pause is still looked at: the recording decides then.
    @Test func whatComesTooLateChangesNothing() async {
        var isAsked = false
        let writer = writer { _, _ in isAsked = true; try? await Task.sleep(for: .milliseconds(300)); return "Too late." }
        line.say("um yes ")
        #expect(await wait { isAsked })
        writer.release()
        #expect(await writer.put("Yes."))
        try? await Task.sleep(for: .milliseconds(500))
        #expect(box.text == "Yes." && !box.writes.contains { $0.contains("Too late") })
    }

    /// Return waits for the last words. What was put right at a pause isn't looked at again.
    @Test func beforeReturnTheRestIsWrittenAndPutRight() async {
        var asked: [String] = []
        let writer = writer { said, _ in asked.append(said); return said.contains("bring") ? "Let's meet, and bring the plan." : "Let's meet." }
        line.say("um let's meet ")
        #expect(await wait { box.text == "Let's meet." })
        line.say("and bring the")
        line.all += " plan"
        writer.release(sending: true)
        #expect(await writer.writeRest(tidying: true))
        #expect(box.text == "Let's meet, and bring the plan." && writer.written == box.text)
        #expect(asked == ["um let's meet", "um let's meet and bring the plan"])
    }

    @Test func whatWasPutRightIsSentAsItIs() async {
        var asked = 0
        let writer = writer { _, _ in asked += 1; return "Yes." }
        line.say("um yes ")
        #expect(await wait { box.text == "Yes." })
        let writes = box.writes.count
        writer.release(sending: true)
        #expect(await writer.writeRest(tidying: true))
        #expect(asked == 1 && box.writes.count == writes && box.text == "Yes.")
    }

    /// Return in the middle of putting it right: that is waited for, not begun anew.
    @Test func whatIsBeingPutRightIsWaitedFor() async {
        var asked = 0
        let writer = writer { _, _ in asked += 1; try? await Task.sleep(for: .milliseconds(300)); return "Yes." }
        line.say("um yes ")
        #expect(await wait { asked == 1 })
        writer.release(sending: true)
        #expect(await writer.writeRest(tidying: true))
        #expect(asked == 1 && box.text == "Yes.")
    }

    @Test func withoutAnAnswerTheWordsAreSentAsTheyWereSaid() async {
        let writer = writer { _, _ in nil }
        line.say("um yes ")
        #expect(await wait { box.text == "um yes" })
        line.all += "we can"
        writer.release(sending: true)
        #expect(await writer.writeRest(tidying: true))
        #expect(box.text == "um yes we can")
    }

    /// Whoever put a letter right by hand still sends it: nothing is missing in the box, and nothing of it is changed.
    @Test func whatWasChangedByHandIsLeftAlone() async {
        let writer = writer { _, _ in "Yes." }
        line.say("um yes ")
        #expect(await wait { box.text == "Yes." })
        box.text = "Yess."; box.cursor.location = 5
        writer.release(sending: true)
        #expect(await writer.writeRest(tidying: true))
        #expect(box.text == "Yess.")
    }

    /// Words that aren't in the box: then nothing is sent.
    @Test func missingWordsAreNoticed() async {
        let writer = writer { _, _ in "Yes." }
        line.say("um yes ")
        #expect(await wait { box.text == "Yes." })
        box.isOurs = false; box.text = ""; box.cursor.location = 0
        line.all += "and no"
        writer.release(sending: true)
        #expect(await !writer.writeRest(tidying: true))
        #expect(box.text.isEmpty)
    }

    @Test func aLongTextIsPutRightFromTheRecording() async {
        let writer = writer { _, _ in "Short." }
        line.say(String(repeating: "word ", count: 3 * BoxText.long / 5 + 1))
        #expect(await wait { box.text.hasSuffix("word") })
        writer.release(sending: true)
        #expect(await !writer.writeRest(tidying: true))
        #expect(box.text != "Short.")
    }

    @Test func escTakesAllOfItAway() async {
        box.text = "Hi."; box.cursor.location = 3
        let writer = writer { _, _ in "Yes." }
        line.say("um yes ")
        #expect(await wait { box.text == "Hi. Yes." })
        await writer.drop().value
        #expect(box.text.trimmingCharacters(in: .whitespaces) == "Hi.")
    }

    /// Somebody clicked into another app: nothing is written there, and the words show next to the pointer.
    @Test func elsewhereTheWordsAreShown() async {
        var shown = ""
        let writer = writer(shows: { shown = $0 })
        line.say("one two ")
        #expect(await wait { box.text == "one two" } && shown.isEmpty)
        box.isOurs = false
        line.say("three ")
        #expect(await wait { shown == "one two three" } && box.text == "one two")
        line.say("four ")
        #expect(await wait { shown == "one two three four" } && box.text == "one two")
        writer.leave()

        shown = ""
        let nowhere = self.writer(isBox: false, shows: { shown = $0 })
        line.say("five ")
        #expect(await wait { shown.hasSuffix("five") } && box.text == "one two")
        nowhere.leave()
    }

    @Test func anOrderIsNotPutRight() async {
        var isAsked = false
        let writer = writer { _, _ in isAsked = true; return "Wrong." }
        line.say("Mic drop, make it polite ")
        try? await Task.sleep(for: .seconds(1.6))
        #expect(box.text.isEmpty && !isAsked && writer.isOrder)
        writer.leave()
    }

    private final class Sound: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        var all: Data { lock.withLock { data } }
        func add(_ more: Data) { lock.withLock { data += more } }
    }
    private struct NoKey: SecretStore { func read() throws -> String? { nil }; func write(_ value: String) throws {}; func delete() throws {} }

    /// It is only a tap once the key is up again, and somebody may be talking by then.
    @Test func theFirstWordIsHeardAfterATap() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: file) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!, count = AVAudioFrameCount(24_000)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        for at in 0..<Int(count) { buffer.floatChannelData![0][at] = 0.5 }
        do { try AVAudioFile(forWriting: file, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]).write(from: buffer) }
        let words = LiveWords(secrets: NoKey(), testAudio: file), sound = Sound()
        words.prepare()
        try await Task.sleep(for: .milliseconds(350)) // the key is down
        words.pass { sound.add($0) }
        try await Task.sleep(for: .milliseconds(1000))
        await words.hush()
        let all = sound.all.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        #expect(all.first.map { $0 > 10_000 } == true && all.filter { $0 > 10_000 }.count > 23_000) // from the first moment, and all of it
        let end = sound.all.count
        try await Task.sleep(for: .milliseconds(250))
        #expect(sound.all.count == end)
    }
}
