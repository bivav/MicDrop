import Metal
import AppKit
import DictationCore
import SwiftUI
import Testing
@testable import MicDropMac

struct PressTests {
    @Test func tapListensUntilTheNextPress() {
        var m = PressMachine()
        #expect(m.down(at: 10) == .start)
        #expect(m.up(at: 10.1) == .keepListening)
        #expect(m.isListening)
        #expect(m.down(at: 15) == .finish)
        #expect(!m.isListening)
        #expect(m.up(at: 15.9) == .none) // a slow second tap must not start again
        #expect(m.down(at: 20) == .start)
    }

    @Test func holdListensUntilLetGo() {
        var m = PressMachine()
        #expect(m.down(at: 10) == .start)
        #expect(m.up(at: 12) == .finish)
        #expect(!m.isListening)
        #expect(m.down(at: 13) == .start)
    }

    @Test func escWhileHoldingIgnoresLettingGo() {
        var m = PressMachine()
        _ = m.down(at: 1)
        #expect(m.cancel() == .drop)
        #expect(m.up(at: 3) == .none)
        #expect(m.cancel() == .none)
        #expect(m.down(at: 4) == .start)
    }

    @Test func escAfterATapDrops() {
        var m = PressMachine()
        _ = m.down(at: 1); _ = m.up(at: 1.1)
        #expect(m.cancel() == .drop)
        #expect(m.down(at: 2) == .start)
    }

    @Test func aLostKeyUpIsEndedByTheNextPress() {
        var m = PressMachine()
        _ = m.down(at: 1)
        #expect(m.down(at: 9) == .finish)
        #expect(m.up(at: 9.1) == .none)
        _ = m.down(at: 10); _ = m.up(at: 10.1); _ = m.down(at: 11) // and its key-up is lost too
        #expect(m.down(at: 12) == .start)
    }

    @Test func theTimeLimitFinishesInsteadOfDropping() {
        var m = PressMachine()
        _ = m.down(at: 1); _ = m.up(at: 1.1)
        #expect(m.timeUp() == .finish)
        #expect(m.timeUp() == .none)
    }
}

@MainActor
struct TyperTests {
    @Test func theClipboardIsGivenBack() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString("mine", forType: .string)
        item.setString("<b>mine</b>", forType: .html)
        board.writeObjects([item])
        let typer = Typer(board: board)
        typer.put("one")
        #expect(board.string(forType: .string) == "one")
        #expect(board.types?.contains(.init("org.nspasteboard.TransientType")) == true)
        typer.put("two") // before the first was given back
        #expect(board.string(forType: .string) == "two")
        try await Task.sleep(for: .seconds(Typer.pasteTime + 0.4))
        #expect(board.string(forType: .string) == "mine")
        #expect(board.string(forType: .html) == "<b>mine</b>")
    }

    @Test func somethingCopiedMeanwhileStays() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents(); board.setString("mine", forType: .string)
        let typer = Typer(board: board)
        typer.put("dictated")
        board.clearContents(); board.setString("newer", forType: .string)
        try await Task.sleep(for: .seconds(Typer.pasteTime + 0.4))
        #expect(board.string(forType: .string) == "newer")
    }

    @Test func spaces() {
        #expect(Typer.spaceNeeded(after: "o") && Typer.spaceNeeded(after: ".") && Typer.spaceNeeded(after: "है"))
        #expect(!Typer.spaceNeeded(after: " ") && !Typer.spaceNeeded(after: "\n") && !Typer.spaceNeeded(after: "("))
    }
}

struct PromptTests {
    @Test func otherLettersAreFound() {
        #expect(EnglishLetters.missing(in: "Kal meeting है"))
        #expect(EnglishLetters.missing(in: "ਕੀ ਹਾਲ"))
        #expect(!EnglishLetters.missing(in: "Kal café mein ₹500, theek hai? 👍 “haan”"))
    }

    @Test func theLastResortHasOnlyEnglishLetters() {
        #expect(EnglishLetters.spellOut("Send it by 5.") == "Send it by 5.")
        let text = EnglishLetters.spellOut("आपका नाम क्या है। Call me")
        #expect(!EnglishLetters.missing(in: text) && text.hasSuffix(". Call me"))
    }
}

struct CommandTests {
    @Test func micDropAtTheStartIsAnOrder() {
        #expect(Trigger.command(in: "Mic drop, can you summarize this?") == "can you summarize this?")
        #expect(Trigger.command(in: "MicDrop. Make it shorter") == "Make it shorter")
        #expect(Trigger.command(in: "mic-drop: fix this") == "fix this")
        #expect(Trigger.command(in: "Um, Mike drop translate it") == "translate it")
        #expect(Trigger.command(in: "Okay, mic drop, isko chhota karo") == "isko chhota karo")
        #expect(Trigger.command(in: "माइक ड्रॉप, इसको छोटा करो") == "इसको छोटा करो")
        #expect(Trigger.command(in: "माइक ड्रॉप इस टेक्स्ट को छोटा कर दो।") == "इस टेक्स्ट को छोटा कर दो।")
        #expect(Trigger.command(in: "Mic drop.") == "")
        #expect(Trigger.command(in: "Make drop. Make this shorter") == "Make this shorter")
        #expect(Trigger.command(in: "My drop, summarize this") == "summarize this")
    }

    @Test func everythingElseIsTyped() {
        for text in ["Can you summarize this?", "He did a mic drop", "Mic drops are fun", "The mic drop, wow", "Microphone drop", "Mic dropped it", "", "Mike dropped by", "My drop off is at 5", "Make drop shadows softer", "Big drop in sales"] {
            #expect(Trigger.command(in: text) == nil, "\(text)")
        }
    }

    @Test func aSelectedParagraphKeepsItsLineBreak() {
        #expect(Material(kind: .selection, text: "one two\n").dressed("• one\n• two") == "• one\n• two\n")
        #expect(Material(kind: .selection, text: " one ").dressed("two") == " two ")
        #expect(Material(kind: .box, text: "one\n").dressed("two") == "two")
    }

    @Test func textsAreComparedWithoutSpaces() {
        #expect("a b\n\nc".squeezed == "a\u{A0}b\nc\u{200B}".squeezed)
        #expect("\u{200B}\n".isBlank && !"a".isBlank)
    }

    @Test func theOrderAndTheTextAreSent() {
        let selected = CommandPrompt.user("shorten it", on: Material(kind: .selection, text: "Long text"))
        #expect(selected.contains("shorten it") && selected.contains("Long text") && selected.contains("selected"))
        #expect(CommandPrompt.user("write a poem", on: Material()).contains("<no_text>"))
        #expect(CommandPrompt.system(words: ["Figma"]).hasSuffix("Figma."))
    }
}

struct ChoiceTests {
    @MainActor @Test func theyAreRemembered() throws {
        let name = "micdrop-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ChoiceStore(defaults: defaults)
        #expect(store.now == Choices(english: false, shortening: .off))
        store.now = ChoiceChange(english: true, shortening: .medium).applied(to: store.now)
        store.now = ChoiceChange(shortening: .strong).applied(to: store.now)
        #expect(ChoiceStore(defaults: defaults).now == Choices(english: true, shortening: .strong))
    }

    private func result(_ json: String) throws -> CommandResult {
        try JSONDecoder().decode(CommandClient.Answer.self, from: Data(json.utf8)).result
    }

    @Test func anOrderChangesOnlyWhatItNames() throws {
        let on = try result(#"{"place":"settings","text":"","english":"on","shortening":"same"}"#)
        #expect(on.change == ChoiceChange(english: true) && on.change.message == "Always English is on")
        let both = try result(#"{"place":"settings","text":"","english":"off","shortening":"strong"}"#)
        #expect(both.change.message == "Always English is off. Shortening is strong")
        #expect(try result(#"{"place":"settings","text":"","english":"same","shortening":"same"}"#).place == .cannot)
        #expect(try result(#"{"place":"replace","text":" hi ","english":"on","shortening":"strong"}"#) == CommandResult(place: .replace, text: "hi"))
    }

    @Test func thePromptFollowsThem() {
        let plain = MacPrompt.text()
        #expect(plain.contains("NEVER translate") && plain.contains("Do NOT condense") && !plain.contains("Shortening:"))
        let english = MacPrompt.text(choices: Choices(english: true))
        #expect(!english.contains("NEVER translate") && english.contains("Write everything in English,") && english.contains("Do NOT condense"))
        for level in [Shortening.light, .medium, .strong] {
            let text = MacPrompt.text(choices: Choices(shortening: level))
            #expect(text.contains("Shortening:") && !text.contains("Do NOT condense") && text.contains("NEVER translate"))
        }
    }
}

struct DashTests {
    @Test func noEmDashIsLeft() {
        let cases = ["Great — let's go": "Great, let's go", "Great—let's go": "Great, let's go", "my friend — Sam — is late": "my friend, Sam, is late",
                     "10—12 people": "10-12 people", "— Sam": "- Sam", "one\n— two\n— three": "one\n- two\n- three", "I was going to—": "I was going to...",
                     "Really? — Yes": "Really? Yes", "Wait —, no": "Wait, no", "he said “wait—”": "he said “wait...”", "a —— b": "a, b", "a ― b": "a, b",
                     "• Poster — by Thursday": "• Poster, by Thursday", "Thanks —\nMeera": "Thanks,\nMeera"]
        for (from, to) in cases { #expect(Dashes.removed(from: from) == to) }
    }

    @Test func otherDashesStay() {
        for text in ["well-known", "Mon – Fri", "10–12", "git commit --amend", "- a list", ""] { #expect(Dashes.removed(from: text) == text) }
    }

    @Test func theAIIsToldToo() {
        #expect(MacPrompt.text().contains("em dash") && CommandPrompt.system(words: []).contains("em dash"))
        #expect(!MacPrompt.text().contains("—") && !CommandPrompt.system(words: []).contains("—"))
    }
}

struct HinglishTests {
    @Test(arguments: [
        ("यार कल की meeting cancel कर दो, मैं नहीं आ पाऊँगा। परसों शाम को छह बजे मिलते हैं।", "yaar kal ki meeting cancel kar do, main nahi aa paunga. parso shaam ko chhe baje milte hain."),
        ("इस message को English में लिखना कि हम थोड़ा late हो जाएंगे", "is message ko English mein likhna ki hum thoda late ho jayenge"),
        ("भारत की राजधानी क्या है?", "bharat ki rajdhani kya hai?"),
        ("आप कब फ्री हो", "aap kab free ho"),
        ("अच्छा ठीक है, मुझे कुछ काम है", "accha theek hai, mujhe kuch kaam hai"),
        ("बदलना, लड़का, सत्य, दोस्त, वाला, चाहिए, गई, पाँच, हूँ, चीज़, बातें, ज्ञान", "badalna, ladka, satya, dost, wala, chahiye, gayi, paanch, hoon, cheez, batein, gyaan"),
        ("१० बजे", "10 baje"), ("Let's go, bro 🙂", "Let's go, bro 🙂"),
    ]) func asPeopleText(hindi: String, english: String) {
        #expect(Hinglish.write(hindi) == english)
        #expect(!EnglishLetters.missing(in: LiveWords.shown(hindi)))
    }

    @Test func anotherScriptIsStillReadable() { #expect(EnglishLetters.spellOut("তুমি কেমন আছো?") == "tumi kemana acho?") }
}

struct MochiTests {
    private static let side = 320

    /// Drawn for real, and read back: rows from the top, blue, green, red, opacity.
    private func picture(_ look: MochiLook, loud: Float) throws -> [UInt8] {
        let painter = try #require(MochiPainter.shared), side = Self.side
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = .shared
        let texture = try #require(painter.device.makeTexture(descriptor: d)), buffer = try #require(painter.paint(look, Array(repeating: loud, count: MochiPainter.levels), into: texture))
        buffer.commit(); buffer.waitUntilCompleted()
        #expect(buffer.error == nil)
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        texture.getBytes(&bytes, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        return bytes
    }
    private var look: MochiLook { var l = MochiLook(); l.middle = [160, 160]; l.time = 0.6; l.phase = 2; return l }
    private func differ(_ a: [UInt8], _ b: [UInt8], x: ClosedRange<Int>, y: ClosedRange<Int>) -> Int {
        var n = 0; for r in y { for c in x { let i = (r * Self.side + c) * 4; if (0..<3).contains(where: { abs(Int(a[i + $0]) - Int(b[i + $0])) > 25 }) { n += 1 } } }; return n
    }

    @Test func theVoiceMovesItsMouthAndItsLight() throws {
        let quiet = try picture(look, loud: 0), loud = try picture(look, loud: 0.9)
        #expect(quiet[(160 * Self.side + 160) * 4 + 3] == 255) // it is not see-through
        #expect(differ(quiet, loud, x: 140...180, y: 160...176) > 40)
        let above = (118 * Self.side + 160) * 4 + 3
        #expect(loud[above] > quiet[above] + 15)
    }

    @Test func itSleepsUntilItListens() throws {
        var asleep = look; asleep.awake = 0
        #expect(try differ(picture(asleep, loud: 0), picture(look, loud: 0), x: 145...175, y: 146...162) > 25) // the eyes
        #expect(try picture(asleep, loud: 0) == picture(asleep, loud: 0.9)) // and nothing pretends to hear
    }

    /// The five lights in the handle, from the bottom up: all off in silence, the lowest first, all of them when it is loud.
    @Test func theLightsClimbWithTheVoice() throws {
        func lit(_ loud: Float) throws -> [Bool] {
            let p = try picture(look, loud: loud)
            return (0..<5).map { i in
                let down = 2.46 - 0.285 * Double(i), x = 160 + Int(26 * down * sin(0.6)), y = 160 + Int(26 * down * cos(0.6)), at = (y * Self.side + x) * 4
                #expect(p[at + 3] == 255) // the handle is there
                return Int(p[at + 2]) - Int(p[at]) > 40 // yellow to pink, not grey
            }
        }
        #expect(try lit(0) == [false, false, false, false, false])
        #expect(try lit(0.45) == [true, true, false, false, false])
        #expect(try lit(1) == [true, true, true, true, true])
    }

    /// At its loudest, and all the way down to the floor, nothing is cut off at the edge of its window.
    @Test func itStaysInsideItsWindow() throws {
        let fall = Fall(), falling = stride(from: 0.02, to: fall.end, by: 0.04).map { Float($0) }
        for t in [Float(0)] + falling {
            var l = look
            if t > 0 { let f = fall.at(Double(t)); l.middle += SIMD2(Float(f.place.x), -Float(f.place.y)) * l.unit; l.gone = t; l.awake = max(0, 1 - t * 8); l.lean = Float(f.lean); l.squash = Float(f.squash) }
            let p = try picture(l, loud: 1), n = Self.side
            #expect((0..<n).allSatisfy { p[$0 * 4 + 3] < 4 && p[((n - 1) * n + $0) * 4 + 3] < 4 && p[$0 * n * 4 + 3] < 4 && p[($0 * n + n - 1) * 4 + 3] < 4 })
        }
    }

    /// Up to 120 times a second.
    @Test func drawingIsLight() throws {
        _ = try picture(look, loud: 0.8)
        let start = Date(); for i in 0..<60 { var l = look; l.phase = Float(i) / 10; _ = try picture(l, loud: 0.8) }
        let each = Date().timeIntervalSince(start) / 60 * 1000
        print("one picture of Mochi: \(String(format: "%.2f", each)) ms")
        #expect(each < 6)
    }

    @Test func itNeverLeavesTheScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(MochiPointer.place(for: NSPoint(x: 500, y: 500), in: screen) == NSPoint(x: 500 + 0.75 * MochiLayer.size, y: 500 - 0.85 * MochiLayer.size))
        let corner = MochiPointer.place(for: NSPoint(x: 1511, y: 1), in: screen)
        #expect(corner.x + MochiLayer.size < 1512 && corner.y - MochiLayer.size > 0)
    }
}

/// macOS stopped showing every window of MicDrop on 30 December 2026, and it went on listening for minutes without Mochi.
@MainActor
struct SeenTests {
    @Test func aMomentIsNoReason() {
        var sight = Sight()
        #expect(sight.look(isSeen: true) == .wait && sight.look(isSeen: false) == .wait && sight.look(isSeen: true) == .wait)
        #expect(sight.look(isSeen: false) == .wait && sight.look(isSeen: false) == .renew)
    }

    @Test func aNewWindowFirstAndThenItGivesUpOnce() {
        var sight = Sight()
        #expect((0..<8).map { _ in sight.look(isSeen: false) } == [.wait, .renew, .wait, .giveUp, .wait, .wait, .wait, .wait])
    }

    @Test func seenAgainItBeginsAnew() {
        var sight = Sight()
        #expect([false, false, true, false, false].map { sight.look(isSeen: $0) } == [.wait, .renew, .wait, .wait, .renew])
    }

    /// Behind all windows, so nobody notices it.
    @Test func mochiGetsAWindowThatIsShown() async {
        var first: Int?, renewed = 0, gaveUp = 0
        let pointer = MochiPointer(behind: true) { window in
            if first == nil { first = window.windowNumber }
            return window.windowNumber != first
        }
        pointer.onRenew = { renewed += 1 }
        pointer.onUnseen = { gaveUp += 1 }
        pointer.show()
        let old = pointer.window
        try? await Task.sleep(for: .seconds(5 * WindowWatch.pause))
        #expect(first == old && pointer.window != old && pointer.isShown && renewed == 1 && gaveUp == 0)
        pointer.hide()
    }

    @Test func itSaysWhenNoWindowIsShown() async {
        var renewed = 0, gaveUp = 0
        let pointer = MochiPointer(behind: true) { _ in false }
        pointer.onRenew = { renewed += 1 }
        pointer.onUnseen = { gaveUp += 1 }
        pointer.show()
        try? await Task.sleep(for: .seconds(7 * WindowWatch.pause))
        #expect(renewed == 1 && gaveUp == 1)
        pointer.hide()
        try? await Task.sleep(for: .seconds(3 * WindowWatch.pause))
        #expect(renewed == 1 && gaveUp == 1) // nobody looks while it doesn't listen
    }

    /// Nobody would know that it still listens: what was said is written, as after another tap.
    @Test func itStopsListeningWhenMochiCannotBeShown() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-unseen-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = AppController(test: TestSetup(folder: folder, audio: folder, server: nil, fakeKey: SelfTest.FakeKey(), ear: Recorder(), sound: LiveEar(),
                                                 run: { _ in }))
        var actions: [PressMachine.Action] = []
        app.watcher.onAction = { actions.append($0) }
        app.pointer.onUnseen()
        try await Task.sleep(for: .milliseconds(50))
        #expect(actions.isEmpty) // it didn't listen
        app.watcher.shortcut = .end
        for down in [true, false] {
            let key = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(Shortcut.end.key), keyDown: down))
            key.flags = []
            _ = app.watcher.handle(down ? .keyDown : .keyUp, key)
        }
        #expect(app.watcher.machine.isListening)
        app.pointer.onUnseen()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!app.watcher.machine.isListening && actions == [.start, .keepListening, .finish] && app.isUnseen)
    }

    @Test func itStartsAgainOnlyWhenNothingIsLostAndNotTwiceInARow() {
        let now = Date()
        #expect(AppController.mayRestart(isBusy: false, last: nil, now: now))
        #expect(!AppController.mayRestart(isBusy: true, last: nil, now: now))
        #expect(!AppController.mayRestart(isBusy: false, last: now.addingTimeInterval(-600), now: now))
        #expect(AppController.mayRestart(isBusy: false, last: now.addingTimeInterval(-3700), now: now))
    }
}

struct FallTests {
    /// Down to the floor and never through it, without a jump, and then it lies still.
    @Test(arguments: [Fall.deepest, 1.2, 0.15, 0]) func itLandsOnTheFloor(floor: Double) {
        let fall = Fall(floor: floor)
        var last = fall.at(0)
        #expect(last.place.y == 0 && abs(last.lean) < 0.01)
        for t in stride(from: 0, through: fall.end, by: 1 / 240) {
            let now = fall.at(t)
            #expect(now.place.y >= -floor - 0.001 && now.squash > 0.6 && now.squash <= 1)
            #expect(abs(now.place.y - last.place.y) < 0.09 && abs(now.lean - last.lean) < 0.09)
            last = now
        }
        #expect(last.place.y == -floor && last.lean < -0.7 && last.squash > 0.999)
        #expect(abs(fall.at(fall.landing).place.y + floor) < 0.001 && fall.landing + fall.bounce < fall.end - 0.3)
    }

    @Test func itsSoundIsRight() throws {
        let wave = Thud.wave(again: Fall().bounce), sound = try #require(NSSound(data: wave))
        #expect(sound.duration > 0.5 && sound.duration < 0.7)
        let samples = wave.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }, top = samples.map { abs(Int($0)) }.max() ?? 0
        #expect(top > 6000 && top < 32_000 && abs(Int(samples.last ?? 0)) < 60) // it is heard, never too loud, and ends without a click
    }
}

struct SwingTests {
    @Test func itLeansWithThePointerAndComesBack() {
        var swing = Swing()
        for _ in 0..<30 { swing.step(9000, 1 / 60) }
        #expect(swing.angle > 0.4 && swing.angle < 1) // to the right, and it never turns over
        for _ in 0..<90 { swing.step(0, 1 / 60) }
        #expect(abs(swing.angle) < 0.01)
    }
}

struct WaveTests {
    /// The voice jumps from silence to loud: the wave may not.
    @Test func theWaveNeverJumps() {
        let motion = WaveMotion()
        var last = 0.0, biggest = 0.0
        for i in 0..<240 {
            motion.step(to: i < 30 || i > 120 ? 0 : 1, at: Double(i) / 60)
            biggest = max(biggest, abs(motion.level(ago: 0) - last)); last = motion.level(ago: 0)
            if i == 60 { #expect(last > 0.9 && motion.level(ago: WaveMotion.memory) < last) } // up within half a second, the ends later
        }
        #expect(biggest < 0.13 && last < 0.05)
    }
}

@MainActor
struct CardTests {
    private func entry(_ said: String, _ typed: String, daysAgo: Double = 0) -> Entry {
        Entry(DictationRecord(createdAt: Date().addingTimeInterval(-daysAgo * 86_400), raw: said, cleaned: typed, status: .done, mimeType: "audio/mp4"))!
    }

    @Test func searchFindsWhatWasSaidAndTyped() {
        let model = CardModel()
        model.entries = [entry("um the poster", "The poster."), entry("कल मिलते हैं", "Kal milte hain.", daysAgo: 1), entry("hello", "Hello.")]
        model.search = "Poster."
        #expect(model.found.map(\.typed) == ["The poster."])
        model.search = "मिलते"
        #expect(model.found.map(\.typed) == ["Kal milte hain."])
        model.resetCard()
        #expect(model.found.count == 3)
    }

    @Test func aFailedOneCanBeTriedAgain() {
        let failed = Entry(DictationRecord(status: .transcribeFailed, mimeType: "audio/mp4", lastError: "No internet"))
        #expect(failed?.failure == "No internet")
        #expect(Entry(DictationRecord(status: .empty, mimeType: "audio/mp4")) == nil)
    }

    @Test func whatWasSaidIsLeftOutOfBackups() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = HistoryStore(directory: AppController.keptHere(folder))
        _ = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func timesAreShort() {
        #expect(!entry("a", "a").when().contains("M"))
        #expect(entry("a", "a", daysAgo: 2).when().count == 3)
        #expect(entry("a", "a", daysAgo: 40).when().contains(" "))
    }
}

@MainActor
struct ShortcutTests {
    private func event(_ key: CGKeyCode, _ down: Bool, _ flags: CGEventFlags = [], at time: TimeInterval? = nil) -> CGEvent {
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: key, keyDown: down)!
        event.flags = flags
        if let time { event.timestamp = CGEventTimestamp(time * 1_000_000_000) }
        return event
    }
    private let option = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)

    @Test func whatCanBePicked() {
        #expect(Shortcut.pick(119, .maskSecondaryFn) == .yes(.end))
        #expect(Shortcut.pick(96, .maskSecondaryFn) == .yes(Shortcut(key: 96)))
        #expect(Shortcut.pick(49, .maskAlternate) == .yes(Shortcut(key: 49, modifiers: CGEventFlags.maskAlternate.rawValue)))
        #expect(Shortcut.pick(61, option) == .yes(Shortcut(key: 61)))
        #expect(Shortcut.pick(53, []) == .cancel)
        func refused(_ key: Int64, _ flags: CGEventFlags) -> Bool { if case .no = Shortcut.pick(key, flags) { true } else { false } }
        #expect(refused(0, []) && refused(0, .maskShift) && refused(9, .maskCommand) && refused(8, [.maskCommand, .maskShift])) // a, A, ⌘V, ⇧⌘C
        #expect(refused(36, []) && refused(51, .maskAlternate) && refused(124, .maskControl) && refused(58, .maskAlternate) && refused(57, []))
    }

    @Test func names() {
        #expect(Shortcut.end.name == "End" && Shortcut(key: 61).name == "Right ⌥" && Shortcut(key: 96).name == "F5")
        #expect(Shortcut(key: 2, modifiers: CGEventFlags([.maskControl, .maskAlternate]).rawValue, letter: "d").name == "⌃⌥D")
        #expect(Shortcut(key: 49, modifiers: CGEventFlags.maskAlternate.rawValue).name == "⌥ Space")
    }

    @Test func itIsRemembered() throws {
        let name = "micdrop-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ChoiceStore(defaults: defaults)
        #expect(store.shortcut == .end)
        store.shortcut = Shortcut(key: 2, modifiers: CGEventFlags.maskAlternate.rawValue, letter: "d")
        #expect(ChoiceStore(defaults: defaults).shortcut == store.shortcut)
    }

    @Test func historyIsOnUntilItIsTurnedOff() throws {
        let name = "micdrop-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ChoiceStore(defaults: defaults)
        #expect(store.savesHistory)
        store.savesHistory = false
        #expect(!ChoiceStore(defaults: defaults).savesHistory)
    }

    @Test func onlyTheShortcutIsTaken() {
        let watcher = KeyWatcher()
        #expect(!watcher.handle(.keyDown, event(0, true)) && !watcher.handle(.keyDown, event(119, true, .maskShift)))
        #expect(!watcher.handle(.keyDown, event(53, true))) // Esc is only ours while listening
        #expect(watcher.handle(.keyDown, event(119, true)) && watcher.machine.isListening && watcher.handle(.keyUp, event(119, false)))
        #expect(watcher.handle(.keyDown, event(53, true)) && !watcher.machine.isListening)
        watcher.shortcut = Shortcut(key: 49, modifiers: CGEventFlags.maskAlternate.rawValue)
        #expect(!watcher.handle(.keyDown, event(119, true)) && !watcher.handle(.keyDown, event(49, true)))
        #expect(watcher.handle(.keyDown, event(49, true, .maskAlternate)) && watcher.machine.isListening)
        #expect(watcher.handle(.keyUp, event(49, false))) // ⌥ was let go first
    }

    @Test func returnEndsTheTalking() async throws {
        let watcher = KeyWatcher()
        var actions: [PressMachine.Action] = [], waits = true, asked = 0
        watcher.onAction = { actions.append($0) }
        func tap() { _ = watcher.handle(.keyDown, event(119, true)); _ = watcher.handle(.keyUp, event(119, false)) }
        tap()
        #expect(!watcher.handle(.keyDown, event(36, true)) && watcher.machine.isListening) // it listens by itself, so Return isn't ours
        watcher.onReturn = { asked += 1; return waits }
        for flags in [CGEventFlags.maskShift, .maskCommand, .maskAlternate, .maskControl] {
            #expect(!watcher.handle(.keyDown, event(36, true, flags)) && watcher.machine.isListening)
        }
        let ours = event(36, true)
        ours.setIntegerValueField(.eventSourceUserData, value: Typer.mark)
        #expect(!watcher.handle(.keyDown, ours) && watcher.machine.isListening && asked == 0)
        #expect(watcher.handle(.keyDown, event(36, true)) && !watcher.machine.isListening && asked == 1)
        let again = event(36, true)
        again.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        #expect(watcher.handle(.keyDown, again) && watcher.handle(.keyUp, event(36, false))) // no app gets half of it
        #expect(!watcher.handle(.keyDown, event(36, true)) && !watcher.handle(.keyUp, event(36, false)) && asked == 1) // it is over
        waits = false
        tap()
        #expect(!watcher.handle(.keyDown, event(76, true)) && !watcher.handle(.keyUp, event(76, false))) // Enter, for the app in front
        #expect(!watcher.machine.isListening && asked == 2)
        try await Task.sleep(for: .milliseconds(50))
        #expect(actions == [.start, .keepListening, .finish, .start, .keepListening, .finish])
    }

    @Test func itOnlyKnowsWhenSomebodyTyped() {
        let watcher = KeyWatcher()
        for key: CGKeyCode in [36, 53, 51, 123] { _ = watcher.handle(.keyDown, event(key, true)) }
        #expect(watcher.typedAt == 0)
        _ = watcher.handle(.keyDown, event(0, true))
        #expect(ProcessInfo.processInfo.systemUptime - watcher.typedAt < 1)
    }

    @Test func aLoneModifierWaitsForALetter() async throws {
        let watcher = KeyWatcher()
        watcher.shortcut = Shortcut(key: 61)
        #expect(event(61, true).type == .flagsChanged)
        #expect(!watcher.handle(.flagsChanged, event(61, true, option)) && !watcher.machine.isListening)
        #expect(!watcher.handle(.keyDown, event(0, true, .maskAlternate)))
        _ = watcher.handle(.flagsChanged, event(61, false))
        try await Task.sleep(for: .seconds(KeyWatcher.aloneTime + 0.1))
        #expect(!watcher.machine.isListening)
        _ = watcher.handle(.flagsChanged, event(61, true, option)); _ = watcher.handle(.flagsChanged, event(61, false)) // a tap
        #expect(watcher.machine.isListening)
        _ = watcher.handle(.flagsChanged, event(61, true, option)); _ = watcher.handle(.flagsChanged, event(61, false)) // and another one ends it
        #expect(!watcher.machine.isListening)
        let start = ProcessInfo.processInfo.systemUptime
        _ = watcher.handle(.flagsChanged, event(61, true, option, at: start))
        try await Task.sleep(for: .seconds(KeyWatcher.aloneTime + 0.1))
        #expect(watcher.machine.isListening) // held
        let ours = event(9, true, .maskCommand)
        ours.setIntegerValueField(.eventSourceUserData, value: Typer.mark)
        #expect(!watcher.handle(.keyDown, ours) && watcher.machine.isListening) // live words are pasted meanwhile
        _ = watcher.handle(.keyDown, event(8, true, .maskAlternate, at: start + 0.3))
        #expect(!watcher.machine.isListening) // it was for the app after all
    }

    /// Longer than a tap, it is for talking: a click or a key meanwhile must not throw away what was said.
    @Test func aLoneModifierKeepsListeningOnceItIsHeld() async throws {
        let watcher = KeyWatcher(), start = ProcessInfo.processInfo.systemUptime, later = start + PressMachine.holdTime + 0.01
        var actions: [PressMachine.Action] = []
        watcher.onAction = { actions.append($0) }
        watcher.shortcut = Shortcut(key: 61)
        _ = watcher.handle(.flagsChanged, event(61, true, option, at: start))
        try await Task.sleep(for: .seconds(KeyWatcher.aloneTime + 0.1))
        #expect(watcher.machine.isListening)
        let click = try #require(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left))
        click.timestamp = CGEventTimestamp(later * 1_000_000_000)
        #expect(!watcher.handle(.leftMouseDown, click)) // the app gets it all the same
        #expect(!watcher.handle(.keyDown, event(8, true, .maskAlternate, at: later)) && watcher.machine.isListening)
        _ = watcher.handle(.flagsChanged, event(56, true, [option, .maskShift], at: later))
        #expect(watcher.machine.isListening)
        _ = watcher.handle(.flagsChanged, event(61, false, at: later + 1))
        #expect(!watcher.machine.isListening)
        try await Task.sleep(for: .milliseconds(50))
        #expect(actions == [.start, .finish])
    }

    @Test func escDropsWhileALoneModifierIsHeld() async throws {
        let watcher = KeyWatcher(), start = ProcessInfo.processInfo.systemUptime
        watcher.shortcut = Shortcut(key: 61)
        _ = watcher.handle(.flagsChanged, event(61, true, option, at: start))
        try await Task.sleep(for: .seconds(KeyWatcher.aloneTime + 0.1))
        #expect(watcher.handle(.keyDown, event(53, true, option, at: start + 2)) && !watcher.machine.isListening)
        #expect(!watcher.handle(.keyDown, event(53, true, .maskCommand)))
    }

    @Test func pickingTakesEveryKey() async throws {
        let watcher = KeyWatcher()
        var picks: [Shortcut.Pick] = []
        watcher.onPick = { picks.append($0) }
        #expect(watcher.handle(.keyDown, event(0, true)) && watcher.handle(.keyUp, event(0, false)))
        #expect(watcher.handle(.keyDown, event(119, true)) && !watcher.machine.isListening)
        _ = watcher.handle(.flagsChanged, event(61, true, option)); _ = watcher.handle(.flagsChanged, event(61, false))
        try await Task.sleep(for: .milliseconds(50))
        #expect(picks.count == 3 && picks[1] == .yes(.end) && picks[2] == .yes(Shortcut(key: 61)))
        watcher.onPick = nil
        #expect(watcher.handle(.keyUp, event(119, false))) // let go after it was picked
        #expect(!watcher.handle(.keyDown, event(0, true)))
    }
}

/// From a sound file to clean text, against tools/pretend_openai.py: MICDROP_TEST_SERVER and MICDROP_TEST_AUDIO.
struct PretendServerTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"] != nil))
    func aRecordingBecomesCleanText() async throws {
        let env = ProcessInfo.processInfo.environment
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = HistoryStore(directory: folder)
        func pipeline(_ client: OpenAIClient) -> MacPipeline {
            MacPipeline(client: client, history: history, commands: CommandClient(secrets: SelfTest.FakeKey()), words: []) {
                Issue.record("read the screen for ordinary dictation"); return Material()
            }
        }
        func dictate(server: URL) async throws -> (UUID, MacOutcome) {
            let record = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
            try history.appendAudio(try Data(contentsOf: URL(fileURLWithPath: env["MICDROP_TEST_AUDIO"]!)), to: record.id)
            let client = OpenAIClient(secrets: SelfTest.FakeKey(), baseURL: server)
            return (record.id, await pipeline(client).process(record.id))
        }
        let good = URL(string: env["MICDROP_TEST_SERVER"]!)!
        #expect(try await dictate(server: good).1 == .type("Let's meet on Wednesday at 6."))
        // Nobody answers: the recording is kept, and trying again works.
        let (id, outcome) = try await dictate(server: URL(string: "http://127.0.0.1:9/v1")!)
        guard case .failed = outcome else { Issue.record("expected a failure, got \(outcome)"); return }
        #expect(FileManager.default.fileExists(atPath: history.audioURL(for: id).path))
        let again = pipeline(OpenAIClient(secrets: SelfTest.FakeKey(), baseURL: good))
        #expect(await again.process(id) == .type("Let's meet on Wednesday at 6."))
    }

    /// Nothing is heard by OpenAI until it is sure that the key is held; then the words come one by one, and all of them at the end.
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"] != nil))
    func wordsComeWhileTheyAreSaid() async throws {
        let env = ProcessInfo.processInfo.environment
        let live = LiveWords(secrets: SelfTest.FakeKey(), server: URL(string: env["MICDROP_TEST_SERVER"]!)!, testAudio: URL(fileURLWithPath: env["MICDROP_TEST_AUDIO"]!))
        var heard: [String] = []
        live.onText = { heard.append($0) }
        live.prepare()
        try await Task.sleep(for: .seconds(0.6))
        #expect(heard.isEmpty)
        live.send()
        for _ in 0..<40 where heard.last?.contains("meet") != true { try await Task.sleep(for: .seconds(0.05)) }
        #expect(heard.first == "um " && heard.last?.hasPrefix("um so let's meet") == true)
        let last = await live.finish()
        #expect(last.isWhole && last.text == "um so let's meet on Tuesday, no, Wednesday at six")
        let count = heard.count
        try await Task.sleep(for: .seconds(0.4))
        #expect(heard.count == count)
    }

    /// Nobody answers: it says so quickly, and the recording is used instead.
    @MainActor @Test func aBrokenLineIsNoticed() async throws {
        let live = LiveWords(secrets: SelfTest.FakeKey(), server: URL(string: "http://127.0.0.1:9/v1")!, testAudio: URL(fileURLWithPath: "/nothing"))
        live.prepare(); live.send()
        let start = Date(), last = await live.finish()
        #expect(!last.isWhole && last.text.isEmpty && Date().timeIntervalSince(start) < 3)
    }
}

struct LiveTextTests {
    /// The pieces as they come in, and what has to be typed for each.
    private func typed(_ pieces: [(String, LiveText.Moment)]) -> [String] {
        var text = LiveText(), heard = ""
        return pieces.map { heard += $0.0; return text.next(heard, $0.1) }
    }

    @Test func aWordIsTypedWhenItIsWhole() {
        #expect(typed([("यार", .talking), (" कल", .talking), (" की मी", .talking), ("टिंग", .talking), (" है", .talking), ("।", .end)])
            == ["", "yaar", " kal ki", "", " meeting", " hai."])
        #expect(typed([(" Can", .talking), (" you", .talking), ("", .pause), (" come", .talking), ("?", .end)]) == ["", "Can", " you", "", " come?"])
    }

    @Test func aWordThatGoesOnAfterAPause() {
        #expect(typed([("On Fri", .pause), ("day", .talking), (" then", .end)]) == ["On Fri", "", "day then"])
        #expect(typed([("मी", .pause), ("टिंग है", .talking), (" कल", .end)]) == ["mi", "", " hai kal"])
        #expect(typed([("कल", .pause), ("म लाओ", .end)]) == ["kal", "am lao"])
    }

    @Test func neverAnEmDash() {
        let all = typed([("Wait — ", .talking), ("what", .pause), (" — ", .talking), ("no — ", .end)]).joined()
        #expect(all == "Wait, what, no...")
    }

    @Test func pressesCarryTwentyLetters() {
        #expect(Typer.pieces(" yaar kal ki meeting cancel kar do") == [" yaar kal ki meeting", " cancel kar do"])
        #expect(Typer.pieces("one\ntwo") == ["one two"])
        let emojis = String(repeating: "👨‍👩‍👧", count: 5)
        #expect(Typer.pieces(emojis).joined() == emojis && Typer.pieces(emojis).allSatisfy { $0.utf16.count <= 20 })
    }

    @Test(arguments: [("", Trigger.Beginning.maybe), ("Mi", .maybe), ("Mic", .maybe), ("Mic dr", .maybe), ("Mic drop", .order), ("Mic drop, process", .order), ("माइक", .maybe), ("माइक ड्रॉप", .order),
                      ("Make", .maybe), ("Make this", .maybe), ("Make this ", .words), ("Make drop", .maybe), ("Make drop. Turn", .order), ("Make drop shipping", .words),
                      ("Okay", .maybe), ("Okay ", .maybe), ("Okay mic drop", .order), ("Okay so let", .words), ("यार कल", .words), ("Can you", .words), ("Mike will come", .words)])
    func anOrderIsNotTyped(heard: String, beginning: Trigger.Beginning) {
        #expect(Trigger.beginning(of: heard, whole: false) == beginning)
        #expect(Trigger.beginning(of: heard, whole: true) == (beginning == .order ? .order : .words))
    }
}
