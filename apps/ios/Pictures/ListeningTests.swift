import DictationCore
import UIKit
import WebKit
import XCTest

/// The keyboard listens by itself, and a whistle presses Return. In a pretend room, where time runs ten times as fast, and with made-up
/// answers (`TryOut`).
@MainActor final class ListeningTests: XCTestCase {
    private var box = PretendBox()
    private lazy var host = PretendHost(box)
    private let views = UIView(), room = Room()
    private var folder: URL!
    private var store: HistoryStore!
    private var model: KeyboardModel!
    private var before: AppSettings!

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        before = .load(from: defaults)
        MadeUpAnswers.wait = 0.05
        MadeUpAnswers.answer = "Hello." // Raw has no dot at the end
        folder = FileManager.default.temporaryDirectory.appending(path: "listening-\(UUID().uuidString)")
        store = HistoryStore(directory: folder)
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first)
        window.addSubview(views)
        if let place = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID) { try? SetupStatus(micGranted: true).merged(into: place) }
        AppSettings(style: .raw, listensByItself: true, whistlePressesReturn: true).save(to: defaults)
        AppSettings.setMicDropped(false, in: defaults)
        model = keyboard()
    }

    override func tearDown() async throws {
        MadeUpAnswers.answer = nil
        MadeUpAnswers.answers = []
        MadeUpAnswers.isOffline = false
        model?.willDisappear()
        before?.save(to: defaults)
        AppSettings.setMicDropped(false, in: defaults)
        views.removeFromSuperview()
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private var defaults: UserDefaults { UserDefaults.appGroup ?? .standard }

    private func keyboard() -> KeyboardModel {
        let recorder = WebAudioRecorder(hostView: views), room = room
        recorder.webView.configuration.userContentController.addUserScript(WKUserScript(source: """
        navigator.mediaDevices.getUserMedia = async () => {
            const audio = new AudioContext(), sound = audio.createOscillator(), out = audio.createMediaStreamDestination();
            sound.connect(out); sound.start(); return out.stream;
        };
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let model = KeyboardModel(recorder: recorder, history: store)
        model.host = host
        model.othersPlay = { false }
        model.newByItself = { ByItself(source: room, history: $1) { room.ear($0) } }
        return model
    }

    private func open() { model.willAppear(); model.didAppear() }

    private func wait(_ seconds: Double = 5, for done: () -> Bool, _ line: UInt = #line) async {
        for _ in 0..<Int(seconds * 100) where !done() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done(), line: line)
    }

    private func openAndListen(_ line: UInt = #line) async {
        open()
        await wait(for: { model.ownListening == .quiet }, line)
    }

    /// Until it has noticed the voice.
    private func talk(_ line: UInt = #line) async {
        room.talks = true
        await wait(for: { model.ownListening == .talking }, line)
        try? await Task.sleep(for: .milliseconds(100)) // a second, for the room
    }

    private func say(_ line: UInt = #line) async {
        await talk(line)
        room.talks = false
        await wait(for: { model.ownListening != .talking }, line)
    }

    private func change(to new: PretendBox) {
        box = new
        host.box = new
        model.textDidChange()
    }

    // MARK: - Listening

    func testItIsOffUntilItIsTurnedOn() async throws {
        AppSettings().save(to: defaults)
        open()
        room.talks = true
        room.whistles = true
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(room.opened, 0)
        XCTAssertEqual(model.ownListening, .off)
        XCTAssertEqual(box.before, "")
    }

    func testEveryPauseWritesWhatWasSaid() async throws {
        await openAndListen()
        XCTAssertTrue(store.all().isEmpty, "Nobody talks, so there is nothing to keep")
        XCTAssertFalse(model.canCancel)
        await talk()
        XCTAssertEqual(store.all().map(\.status), [.recording], "Safe from the first word on")
        XCTAssertTrue(model.canCancel)
        XCTAssertEqual(box.before, "", "It isn't written while it is said")
        room.talks = false
        await wait(for: { box.before == "Hello" })
        XCTAssertEqual(model.ownListening, .quiet)
        MadeUpAnswers.answer = "How are you?"
        await say()
        await wait(for: { box.before == "Hello How are you?" })
        await wait(for: { model.sentences == 0 })
        XCTAssertEqual(store.all().map(\.status), [.done, .done])
        XCTAssertEqual(store.all().map(\.mimeType), ["audio/mp4", "audio/mp4"])
        XCTAssertNil(model.restyle, "The row would take the place of all else")
        XCTAssertEqual(room.opened, 1, "The microphone stays on between them")
    }

    func testTheyAreTypedInTheOrderTheyWereSaid() async throws {
        await openAndListen()
        MadeUpAnswers.answers = [("One.", 1), ("Two.", 0.1)]
        await say()
        await say()
        await wait(for: { MadeUpAnswers.answers.isEmpty })
        XCTAssertEqual(model.sentences, 2)
        await wait(for: { model.sentences == 0 })
        XCTAssertEqual(box.before, "One Two")
    }

    /// "Mic drop, …" works here as well, and in its turn.
    func testAnOrderWithoutATap() async throws {
        await openAndListen()
        MadeUpAnswers.answers = [("One.", 0.4), ("Two.", 0.1), ("Mic drop, undo that.", 0.1), ("Three.", 0.3)]
        for _ in 0..<4 { await say() }
        await wait(for: { MadeUpAnswers.answers.isEmpty && model.sentences == 0 })
        XCTAssertEqual(box.before, "One Three")
        XCTAssertEqual(model.ownListening, .quiet)
        // One that can't be done says so, it goes on, and a whistle sends nothing
        box.sendsWithReturn = true
        MadeUpAnswers.answers = [("Mic drop.", 0.3)]
        await talk()
        room.talks = false
        await whistle()
        await wait(for: { model.mic == .error(Strings.Message.orderEmpty) })
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(box.before, "One Three")
        XCTAssertEqual(box.sent, [])
        await wait(for: { model.ownListening == .quiet })
    }

    /// What was said without a tap before it is still written, but says nothing then: the mic is busy.
    func testWhatWasSaidBeforeDoesNotEndADictation() async throws {
        MadeUpAnswers.answers = [("Mic drop.", 5)]
        await openAndListen()
        await say()
        model.longPressMic()
        await wait(20, for: { if case .recording = model.mic { true } else { false } })
        await wait(10, for: { model.sentences == 0 })
        guard case .recording = model.mic else { return XCTFail("It ended it: \(model.mic)") }
        model.cancelDictation()
        await wait(for: { model.mic == .idle })
    }

    func testTypingEndsItButReturnAndDeleteDoNot() async throws {
        await openAndListen()
        model.returnKey()
        model.backspacePressBegan()
        model.backspacePressEnded()
        XCTAssertEqual(model.ownListening, .quiet)
        await talk()
        model.type("a")
        XCTAssertEqual(model.ownListening, .off)
        await wait(for: { box.before == "A Hello" }) // what was said until then is written
        XCTAssertNotNil(store.all().first)
        room.talks = true
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(model.ownListening, .off)
        XCTAssertEqual(box.before, "A Hello")
        // Sent with the button of the app: the next message can be said again
        room.talks = false
        try await Task.sleep(for: .seconds(0.5))
        box.before = ""
        model.textDidChange()
        await wait(for: { model.ownListening == .quiet })
    }

    func testTheCrossDropsWhatIsSaidAndWhatIsWritten() async throws {
        await openAndListen()
        MadeUpAnswers.answers = [("One.", 0.5), ("Two.", 0.5)]
        await say()
        await talk()
        XCTAssertEqual(model.sentences, 1)
        model.cancelDictation()
        XCTAssertEqual(model.ownListening, .off)
        XCTAssertFalse(model.canCancel)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(box.before, "")
        XCTAssertTrue(store.all().isEmpty)
        MadeUpAnswers.answers = []
        room.talks = false
        model.tapMic()
        await wait(for: { model.ownListening == .quiet })
        await say()
        await wait(for: { box.before == "Hello" })
    }

    /// Never typed into another box than the one it was said in.
    func testAnotherBoxGetsNothingOfIt() async throws {
        await openAndListen()
        MadeUpAnswers.answers = [("One.", 0.4), ("Two.", 0.1)]
        let first = box
        await talk()
        change(to: PretendBox())
        XCTAssertEqual(model.sentences, 1)
        room.talks = false
        await wait(for: { model.sentences == 0 })
        XCTAssertEqual(first.before + box.before, "")
        XCTAssertEqual(store.all().map(\.status), [.done])
        XCTAssertEqual(model.mic, .error(Strings.Message.savedToHistory))
        await say()
        await wait(for: { box.before == "Two" })
        XCTAssertEqual(first.before, "")
    }

    func testClosedMeanwhile() async throws {
        await openAndListen()
        await talk()
        model.willDisappear()
        XCTAssertEqual(model.ownListening, .off)
        await wait(for: { store.all().map(\.status) == [.done] })
        await wait(for: { !room.isOpen })
        XCTAssertEqual(box.before, "")
        room.talks = false
        await openAndListen()
        XCTAssertEqual(model.mic, .error(Strings.Message.savedToHistory))
    }

    func testNobodyTalks() async throws {
        model.patience = .seconds(0.6)
        AppSettings(style: .raw, listensByItself: true).save(to: defaults)
        await openAndListen()
        await wait(for: { model.ownListening == .off && !room.isOpen })
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(room.opened, 1)
        change(to: PretendBox())
        await wait(for: { model.ownListening == .quiet })
    }

    func testNotForPasswordsAndCodes() async throws {
        box.isSecureTextEntry = true
        open()
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(room.opened, 0)
        let code = PretendBox()
        code.textContentType = .oneTimeCode
        change(to: code)
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(room.opened, 0)
        change(to: PretendBox())
        await wait(for: { model.ownListening == .quiet })
        change(to: code)
        await wait(for: { !room.isOpen })
    }

    /// The microphone could stop the music.
    func testNotOverMusicUnlessAsked() async throws {
        model.othersPlay = { true }
        open()
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(room.opened, 0)
        model.tapMic()
        await wait(for: { model.ownListening == .quiet })
        try await Task.sleep(for: .seconds(1.1))
        XCTAssertTrue(room.isOpen, "It plays on, and nobody ends it for that")
        model.tapMic()
        XCTAssertEqual(model.ownListening, .off)
        XCTAssertEqual(model.mic, .idle)
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(model.ownListening, .off, "The user ended it")
    }

    func testANoiseIsNothingToTalkAbout() async throws {
        MadeUpAnswers.answer = ""
        await openAndListen()
        await say()
        await wait(for: { model.sentences == 0 })
        XCTAssertEqual(model.mic, .idle)
        XCTAssertEqual(model.ownListening, .quiet)
    }

    func testWithoutAConnectionItStops() async throws {
        MadeUpAnswers.isOffline = true
        await openAndListen()
        await say()
        await wait(for: { model.sentences == 0 })
        XCTAssertEqual(model.mic, .error(Strings.Message.offlineSaved))
        await wait(for: { model.ownListening == .off })
        XCTAssertEqual(store.all().map(\.status), [.transcribeFailed])
    }

    func testWithHistoryOffNothingIsKept() async throws {
        AppSettings(style: .raw, keepsHistory: false, listensByItself: true).save(to: defaults)
        await openAndListen()
        await say()
        await wait(for: { box.before == "Hello" && model.sentences == 0 })
        XCTAssertTrue(store.all().isEmpty)
    }

    /// Held, the mic is what it always was. It has the recorder for itself.
    func testADictationThatWasAskedFor() async throws {
        await openAndListen()
        model.longPressMic()
        await wait(20, for: { if case .recording = model.mic { true } else { false } })
        XCTAssertFalse(room.isOpen)
        XCTAssertEqual(model.ownListening, .off)
        try await Task.sleep(for: .seconds(1.5))
        model.tapMic()
        await wait(20, for: { box.before == "Hello" })
    }

    /// As after every dictation, also when nobody is talking just then. ✕ only makes it go away.
    func testATapDropsMochi() async throws {
        let stage = MochiStage(model: model, isStill: { false })
        var drops = 0
        stage.onDrop = { _ in drops += 1 }
        views.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.totalHeight)
        for view in [stage.seat, stage] {
            view.frame = views.bounds
            views.addSubview(view)
        }
        await openAndListen()
        await wait(for: { model.showsMochi })
        try await Task.sleep(for: .seconds(1.2)) // sooner, the tap was meant to begin it
        model.tapMic()
        await wait(for: { drops == 1 })
        await wait(for: { !model.showsMochi })
        XCTAssertEqual(model.ownListening, .off)
        // And in the middle of a sentence: once
        model.tapMic()
        await wait(for: { model.showsMochi })
        try await Task.sleep(for: .seconds(1.2))
        await talk()
        model.tapMic()
        await wait(for: { box.before == "Hello" && !model.showsMochi })
        XCTAssertEqual(drops, 2)
        room.talks = false
        model.tapMic()
        await wait(for: { model.showsMochi })
        try await Task.sleep(for: .seconds(1.2))
        await talk()
        model.cancelDictation()
        await wait(for: { !model.showsMochi })
        XCTAssertEqual(drops, 2)
    }

    /// "It should only come back when I call it back. It shouldn't come back every time it goes to a new input field."
    func testADroppedMicStaysAwayUntilItIsCalledBack() async throws {
        func staysOff(_ why: String, _ line: UInt = #line) async {
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(100))
                guard model.ownListening == .off, !model.hearsWhistles else { return XCTFail(why, line: line) }
            }
            XCTAssertFalse(room.isOpen, why, line: line)
        }
        for drops in ["a tap", "the cross"] {
            await openAndListen()
            try await Task.sleep(for: .seconds(1.2)) // sooner, the tap was meant to begin it
            if drops == "a tap" { model.tapMic() } else { await talk(); model.cancelDictation(); room.talks = false }
            await wait(for: { model.ownListening == .off && !room.isOpen })
            await staysOff("The same box, after \(drops)")
            change(to: PretendBox())
            await staysOff("Another box, after \(drops)")
            box.before = "Hi"
            model.textDidChange()
            try await Task.sleep(for: .seconds(0.6))
            box.before = ""
            model.textDidChange()
            await staysOff("The message was sent, after \(drops)")
            model.willDisappear()
            change(to: PretendBox())
            open()
            await staysOff("The keyboard opened again, after \(drops)")
            model.willDisappear()
            model = keyboard() // iOS had ended it
            open()
            await staysOff("Another keyboard, after \(drops)")

            model.tapMic()
            await wait(for: { model.ownListening == .quiet })
            change(to: PretendBox())
            await wait(for: { box.documentIdentifier == host.box.documentIdentifier && model.ownListening == .quiet })
            await say()
            await wait(for: { box.before == "Hello" })
            model.willDisappear()
            await wait(for: { !room.isOpen })
            model = keyboard()
            change(to: PretendBox())
        }
    }

    /// For one dictation as always: that calls nothing back.
    func testItStaysDroppedWhereItCannotListen() async throws {
        await openAndListen()
        try await Task.sleep(for: .seconds(1.2))
        model.tapMic()
        await wait(for: { model.ownListening == .off })
        let secret = PretendBox()
        secret.isSecureTextEntry = true
        change(to: secret)
        model.tapMic()
        XCTAssertTrue(AppSettings.isMicDropped(in: defaults))
        model.cancelDictation()
        change(to: PretendBox())
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertEqual(model.ownListening, .off)
        // The switch starts it anew
        model.willDisappear()
        AppSettings(style: .raw).save(to: defaults)
        AppSettings(style: .raw, listensByItself: true).save(to: defaults)
        await openAndListen()
    }

    // MARK: - The microphone

    /// From one box to the next and back, faster than the microphone opens.
    func testQuickChangesNeverLeaveItStuck() async throws {
        room.slow = 0.12
        var boxes = [PretendBox(), PretendBox(), PretendBox()]
        boxes[1].isSecureTextEntry = true
        for round in 0..<60 {
            switch round * 7 % 5 {
            case 0: model.willDisappear()
            case 1, 2: open()
            case 3: change(to: boxes[round % 3])
            default: model.tapMic()
            }
            try await Task.sleep(for: .milliseconds(round * 37 % 90))
        }
        change(to: PretendBox())
        open()
        await wait(for: { model.ownListening == .quiet })
        await say()
        await wait(for: { box.before == "Hello" })
        model.willDisappear()
        await wait(for: { !room.isOpen })
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertFalse(room.isOpen)
        XCTAssertFalse(room.wasOpenedTwice)
        boxes = []
    }

    func testTheNextKeyboardWaitsForTheLastOne() async throws {
        room.slow = 0.2
        await openAndListen()
        model.willDisappear()
        model = keyboard()
        await openAndListen()
        XCTAssertFalse(room.wasOpenedTwice)
        XCTAssertEqual(room.opened, 2)
    }

    func testWithoutAMicrophoneItSaysSo() async throws {
        room.isMissing = true
        open()
        await wait(for: { model.mic == .error(Strings.Message.microphoneUnavailable) })
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(room.opened, 1, "It doesn't try again and again")
        room.isMissing = false
        model.tapMic()
        await wait(for: { model.ownListening == .quiet })
    }

    func testSomebodyElseTakesTheMicrophone() async throws {
        await openAndListen()
        await talk()
        room.goAway()
        XCTAssertEqual(model.ownListening, .off)
        XCTAssertEqual(model.mic, .error(Strings.Message.microphoneStoppedEarly))
        await wait(for: { box.before == "Hello" })
    }

    /// iOS may leave a microphone open that hears nothing at all.
    func testASilentMicrophoneIsOpenedAgain() async throws {
        room.deafUntil = 2
        let mic = OpenMic(source: room)
        var heard = 0
        mic.silence = .seconds(0.3)
        mic.onSound = { if $0.contains(where: { $0 != 0 }) { heard += 1 } }
        mic.isWanted = true
        await wait(for: { mic.check(); return heard > 0 })
        XCTAssertEqual(room.cleaned, [false, true], "The second time as iOS cleans it")
        mic.isWanted = false
        await wait(for: { !room.isOpen })
        room.deafUntil = 100
        var gaveUp = false
        mic.onEnd = { gaveUp = $0 }
        mic.isWanted = true
        await wait(for: { mic.check(); return gaveUp })
        await wait(for: { !room.isOpen })
        XCTAssertFalse(mic.isWanted)
    }

    // MARK: - The whistle

    func testAWhistlePressesReturn() async throws {
        AppSettings(style: .raw, whistlePressesReturn: true).save(to: defaults)
        box.sendsWithReturn = true
        open()
        await wait(for: { model.hearsWhistles })
        XCTAssertEqual(model.ownListening, .off)
        room.talks = true
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertTrue(store.all().isEmpty, "Only the whistle counts")
        room.talks = false
        try await Task.sleep(for: .milliseconds(100))
        model.type("a")
        await whistle()
        await wait(for: { box.sent == ["A"] })
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(box.sent, ["A"], "Once")
        XCTAssertEqual(model.mic, .idle)
        model.type("b")
        await whistle()
        await wait(for: { box.sent == ["A", "B"] })
        XCTAssertEqual(box.before, "")
        model.whistlePatience = .seconds(0.3)
        await wait(for: { !model.hearsWhistles && !room.isOpen })
        model.type("b")
        await wait(for: { model.hearsWhistles })
    }

    /// Most chats on the iPhone keep sending for their own button.
    func testNoNewLineWhereReturnDoesNotSend() async throws {
        AppSettings(style: .raw, whistlePressesReturn: true).save(to: defaults)
        model.lineShows = .seconds(1)
        for shows in ["all", "one line", "nothing after a return"] {
            let new = PretendBox()
            (new.before, new.showsOneLine, new.showsNothingAfterReturn) = ("On my way", shows == "one line", shows == "nothing after a return")
            change(to: new)
            if shows == "all" { open() }
            await wait(for: { model.hearsWhistles })
            await whistle()
            await wait(for: { box.before == "On my way\n" })
            await wait(for: { box.before == "On my way" })
            XCTAssertEqual(model.mic, .error(Strings.Message.cannotSend), shows)
            try await Task.sleep(for: .seconds(0.4))
            XCTAssertEqual(box.deletes, 1, shows)
            await wait(for: { model.hearsWhistles }) // it goes on
        }
        // What was typed after it stays, with the line
        await whistle()
        await wait(for: { box.before == "On my way\n" })
        model.type("x")
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertEqual(box.before, "On my way\nX")
    }

    /// Without waiting for the pause.
    func testTheWordsBeforeTheWhistleComeFirst() async throws {
        box.sendsWithReturn = true
        await openAndListen()
        MadeUpAnswers.answers = [("One.", 0.6), ("Two.", 0.1)]
        await say()
        await talk()
        room.talks = false
        await whistle()
        XCTAssertEqual(box.before, "")
        await wait(for: { box.sent == ["One Two"] })
        XCTAssertEqual(model.ownListening, .quiet)
    }

    /// What is sent can't be taken back.
    func testNothingIsSentWithoutItsWords() async throws {
        await openAndListen()
        await talk()
        MadeUpAnswers.isOffline = true
        room.talks = false
        await whistle()
        await wait(for: { model.sentences == 0 })
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(box.before, "")
        // And not in another box
        MadeUpAnswers.isOffline = false
        MadeUpAnswers.answers = [("One.", 0.5)]
        model.tapMic()
        await wait(for: { model.ownListening == .quiet })
        await talk()
        room.talks = false
        await whistle()
        let first = box
        change(to: PretendBox())
        await wait(for: { model.sentences == 0 })
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(first.before + box.before, "")
    }

    private func whistle() async {
        room.whistles = true
        try? await Task.sleep(for: .milliseconds(80))
        room.whistles = false
        try? await Task.sleep(for: .milliseconds(200))
    }
}

/// A room with a microphone. Somebody talks or whistles in it, or not.
@MainActor private final class Room: SoundSource {
    var talks = false, whistles = false
    /// How long it takes to open and to close.
    var slow = 0.0
    var isMissing = false
    /// Before it is opened so often, it hears nothing at all.
    var deafUntil = 0
    private(set) var isOpen = false, wasOpenedTwice = false, opened = 0, cleaned: [Bool] = []
    private var isBusy = false, gone: (() -> Void)?, clock: Task<Void, Never>?
    private struct Missing: Error {}

    func open(clean: Bool, sound: @escaping (Data) -> Void, level: @escaping (Float) -> Void, gone: @escaping () -> Void) async throws {
        opened += 1
        cleaned.append(clean)
        if isOpen || isBusy { wasOpenedTwice = true }
        isBusy = true
        try? await Task.sleep(for: .seconds(slow))
        isBusy = false
        if isMissing { throw Missing() }
        isOpen = true
        self.gone = gone
        let piece = Data(repeating: opened < deafUntil ? 0 : 1, count: LiveSession.rate / 5) // a tenth of a second
        clock = Task {
            while !Task.isCancelled {
                sound(piece)
                level(talks ? 0.5 : 0)
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    func close() async {
        clock?.cancel()
        isBusy = true
        try? await Task.sleep(for: .seconds(slow))
        (isBusy, isOpen) = (false, false)
    }

    func goAway() { clock?.cancel(); gone?() }

    /// Hears at once what goes on.
    func ear(_ tell: @escaping @Sendable (Heard) -> Void) -> (Data) -> Void {
        var ticks = 0
        return { [weak self] _ in
            guard let self else { return }
            ticks += 1
            MainActor.assumeIsolated {
                tell(Heard(speech: self.talks ? 0.8 : 0.2, whistle: self.whistles ? 1 : 0.01, level: self.talks || self.whistles ? (ticks % 3 == 0 ? -16 : -28) : -50, at: Double(ticks) / 10))
            }
        }
    }
}
