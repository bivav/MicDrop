#if DEBUG || MICDROP_TESTING
import AppKit
import Carbon.HIToolbox
import DictationCore

/// Started by ./selftest.sh. Presses the shortcut for real, "hears" a sound file instead of the microphone, and types only into
/// its own window. With a pretend server the real key is never read; without one it checks the real key once.
@MainActor
struct SelfTest {
    struct FakeKey: SecretStore {
        func read() throws -> String? { "sk-test-not-a-real-key-000000" }
        func write(_ value: String) throws {}
        func delete() throws {}
    }

    /// The only app that may get the test's keys. When another one is in front, someone is using the Mac: the test
    /// stops and presses nothing more.
    @MainActor final class Gate {
        var pid: pid_t? = ProcessInfo.processInfo.processIdentifier
        var stopped = false
        private var fingers: Any?
        private(set) var why = "another window came in front"
        var held: Set<CGKeyCode> = []
        /// Set when MicDrop is allowed for some apps only. macOS doesn't give keys pressed by a program to who reserved them, so
        /// End and Esc go straight to it. Whether the real ones arrive, only a finger can tell.
        weak var reserved: KeyWatcher?

        func isOpen() -> Bool {
            if let pid, NSWorkspace.shared.frontmostApplication?.processIdentifier != pid { stopped = true }
            return !stopped
        }

        /// Also when the other app is gone again before the next key: what was tested meanwhile says nothing.
        func watch(besides browser: pid_t?) {
            let ours = [ProcessInfo.processInfo.processIdentifier, browser]
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] change in
                let app = (change.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                MainActor.assumeIsolated { if let self, self.pid != nil, let app, !ours.contains(app) { self.stopped = true } }
            }
            // A click or a key of somebody who came back to the Mac changes what listens, and is no mistake of the app
            fingers = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
                let from = event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) ?? 0, what = event.type == .keyDown ? "a key" : "a click"
                guard from != Int64(getpid()) else { return }
                MainActor.assumeIsolated { if let self, !self.stopped { self.stopped = true; self.why = "\(what) \(from == 0 ? "of a finger" : "from program \(from)")" } }
            }
        }
    }

    let gate = Gate()
    let folder: URL
    let audio: URL
    let server: URL?
    let report: URL
    /// A separate Chrome with tools/boxes.html, for orders in a real app.
    let browser: pid_t?
    /// ./selftest.sh password: only the password box, and what comes after it.
    let onlyPassword = ProcessInfo.processInfo.environment["MICDROP_TEST_ONLY"] == "password"
    /// ./selftest.sh clipboard: only ⌃⌘V, and typing what was copied.
    let onlyClipboard = ProcessInfo.processInfo.environment["MICDROP_TEST_ONLY"] == "clipboard"
    /// ./selftest.sh chrome: only the separate Chrome. Since macOS 27.3 an app that is allowed for some apps can't press keys
    /// in its own window.
    let onlyBrowser = ProcessInfo.processInfo.environment["MICDROP_TEST_ONLY"] == "chrome"
    /// ./selftest.sh boxes: only listening by itself, in our own window and in the separate Chrome.
    let onlyBoxes = ProcessInfo.processInfo.environment["MICDROP_TEST_ONLY"] == "boxes"
    /// ./selftest.sh along: only what is written along while somebody talks.
    let onlyAlong = ProcessInfo.processInfo.environment["MICDROP_TEST_ONLY"] == "along"
    var setup: TestSetup { TestSetup(folder: folder, audio: audio, server: server, fakeKey: server == nil ? nil : FakeKey(), ear: Recorder { [voice, audio] in PretendVoice(file: $0, sound: audio, voice: voice) }, sound: PretendSound(speech: audio, voice: voice), run: run) }
    /// How loud it is in the pretend room.
    let voice = Voice()

    final class Voice: @unchecked Sendable {
        private let lock = NSLock()
        private var talks = false, whistles = false
        var isTalking: Bool { get { lock.withLock { talks } } set { lock.withLock { talks = newValue } } }
        var isWhistling: Bool { get { lock.withLock { whistles } } set { lock.withLock { whistles = newValue } } }
    }

    /// What there is to hear: the words in the sound file, a whistle, or a quiet room.
    private final class PretendSound: SoundSource, @unchecked Sendable {
        private let queue = DispatchQueue(label: "micdrop.pretend"), words: [Int16], voice: Voice
        private var timer: DispatchSourceTimer?
        private var at = 0, turn = 0.0
        init(speech: URL, voice: Voice) {
            let sound = LiveEar.sound(of: speech) ?? Data()
            let all = sound.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
            words = Array(all.drop { abs(Int($0)) < 300 })
            self.voice = voice
        }

        func start(_ onSound: @escaping @Sendable (Data) -> Void) {
            queue.async { [self] in
                timer?.cancel()
                let timer = DispatchSource.makeTimerSource(queue: queue), count = Int(LiveWords.rate / 25)
                timer.schedule(deadline: .now(), repeating: .milliseconds(40), leeway: .milliseconds(1))
                timer.setEventHandler { [self] in
                    if !voice.isTalking { at = 0 }
                    if !voice.isWhistling { turn = 0 } // every whistle is the same one
                    var piece = (0..<count).map { _ in Int16.random(in: -60...60) }
                    for place in 0..<count {
                        if voice.isTalking, !words.isEmpty { piece[place] &+= words[at % words.count] / 2; at += 1 }
                        if voice.isWhistling {
                            turn += 2 * .pi * (1500 + 250 * sin(turn / 3000)) / LiveWords.rate // it goes up and down a little
                            piece[place] &+= Int16(5000 * sin(turn))
                        }
                    }
                    onSound(piece.withUnsafeBytes { Data($0) })
                }
                timer.resume()
                self.timer = timer
            }
        }

        func stop(_ done: (@Sendable () -> Void)?) { queue.async { [self] in timer?.cancel(); timer = nil; done?() } }
    }

    /// Hears the sound file, as loud as `voice` says.
    private final class PretendVoice: Microphone, @unchecked Sendable {
        private let file: URL, sound: URL, voice: Voice, lock = NSLock()
        private var began: Date?
        init(file: URL, sound: URL, voice: Voice) { self.file = file; self.sound = sound; self.voice = voice }
        var isRecording: Bool { lock.withLock { began != nil } }
        var currentTime: TimeInterval { lock.withLock { began.map { Date().timeIntervalSince($0) } ?? 0 } }
        var level: Float { voice.isTalking ? .random(in: -30...(-16)) : -62 }
        var peak: Float { level + 8 }
        func updateMeters() {}
        func record() -> Bool { try? Data(contentsOf: sound).write(to: file); lock.withLock { began = Date() }; return true }
        func stop() { lock.withLock { began = nil } }
        func onEnd(_ tell: @escaping @Sendable () -> Void) {}
    }

    init?() {
        let env = ProcessInfo.processInfo.environment
        guard let report = env["MICDROP_SELFTEST"], let audio = env["MICDROP_TEST_AUDIO"] else { return nil }
        self.report = URL(fileURLWithPath: report)
        self.audio = URL(fileURLWithPath: audio)
        server = env["MICDROP_TEST_SERVER"].flatMap(URL.init(string:)).flatMap { $0.host == "127.0.0.1" ? $0 : nil }
        browser = env["MICDROP_TEST_BROWSER"].flatMap { pid_t($0) }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-selftest-\(UUID().uuidString)")
    }

    func run(_ app: AppController) {
        Task { @MainActor in
            if app.watcher.access == .someApps { gate.reserved = app.watcher }
            var lines: [String] = []
            @MainActor func note(_ name: String, _ ok: Bool, _ detail: String = "") { if gate.stopped { return }; lines.append("\(ok ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : ": \(detail)")")
                try? lines.joined(separator: "\n").write(to: report.appendingPathExtension("part"), atomically: true, encoding: .utf8) // if it gets stuck
            }

            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "MicDrop is testing itself" // not in shared/design: only for ./selftest.sh
            window.isReleasedWhenClosed = false
            let text = NSTextView(frame: window.contentView!.bounds)
            text.font = .systemFont(ofSize: 14)
            text.allowsUndo = true
            window.contentView = text
            window.center()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(text)
            let clipboard = NSPasteboard.general.string(forType: .string)

            _ = await wait(8) { app.watcher.isRunning && NSApp.isActive }
            note("End key can be used", app.watcher.isRunning)
            note("test window is in front", NSApp.isActive)
            _ = await wait(3) { NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier } // it hears of it a little later
            gate.watch(besides: browser)
            if app.watcher.isRunning, NSApp.isActive {
                if onlyAlong {
                    await tryAlongAfterTap(app, text, note)
                    await tryAlong(app, text, note)
                    if let browser, gate.isOpen() { await tryAlong(in: browser, app, note) }
                    app.choices.listensInBoxes = false
                    note("the clipboard is given back", NSPasteboard.general.string(forType: .string) == clipboard)
                } else if onlyBoxes {
                    await tryBoxes(app, text, note)
                    if let browser, gate.isOpen() { await tryBoxes(in: browser, app, note) }
                    app.choices.listensInBoxes = false
                    note("the clipboard is given back", NSPasteboard.general.string(forType: .string) == clipboard)
                } else {
                if !onlyPassword, !onlyBrowser { await tryClipboard(app, text, note) }
                if !onlyPassword, !onlyClipboard, !onlyBrowser {
                // Tap, talk, tap
                press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.9)
                note("tap keeps listening", app.note.model.state == .listening && app.note.model.locked)
                note("what is said is in History from the start", app.history.all().first?.status == .recording)
                note("Mochi is on the screen meanwhile", app.pointer.isOnScreen && !app.note.isOnScreen)
                note("a tap shows no words yet", app.note.model.heard.isEmpty)
                note("the pointer is Mochi", app.pointer.isShown && MochiPointer.arrowIsVisible == false)
                press(119, down: true); await pause(0.08); press(119, down: false)
                let first = await wait(25) { !text.string.isEmpty }
                note("tap, talk, tap types the words", first, text.string)
                let came = Date(), isBack = await wait(1) { !app.pointer.isShown && MochiPointer.arrowIsVisible == true }
                note("the arrow is back", isBack, String(format: "%.2f s after the words, Mochi %@", Date().timeIntervalSince(came), app.pointer.isShown ? "still there" : "gone"))
                await pause(Typer.pasteTime + 0.3)
                let afterFirst = text.string

                if server != nil {
                    // Hold, let go
                    press(119, down: true); await pause(0.9)
                    note("holding listens", app.note.model.state == .listening && !app.note.model.locked)
                    let live = await wait(4) { text.string.contains("meet on") }
                    note("while holding, the words are typed as they are said", live && app.note.model.state == .listening && !app.note.isOnScreen, String(text.string.dropFirst(afterFirst.count)))
                    press(119, down: false)
                    note("“Writing...” is next to the pointer", await wait(1) { app.note.model.state == .writing && app.note.isOnScreen && !app.pointer.isShown })
                    _ = await wait(10) { text.string.hasSuffix("at six") }
                    await pause(0.5)
                    note("letting go types the rest, just as it was said", text.string == afterFirst + " um so let's meet on Tuesday, no, Wednesday at six", String(text.string.dropFirst(afterFirst.count)))
                    note("a space goes between two dictations", text.string.dropFirst(afterFirst.count).hasPrefix(" "))
                    await pause(Typer.pasteTime + 0.3)
                    // A click on the mic in the menu bar ends it too
                    press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.6)
                    let long = text.string.count
                    if app.watcher.machine.isListening { app.iconClicked() }
                    note("a click on the icon ends the talking, and the words are typed", await wait(8) { text.string.count > long } && !app.watcher.machine.isListening && !app.card.model.isOpen)
                    await pause(Typer.pasteTime + 0.3)
                    // Esc drops it
                    let before = text.string, kept = app.history.all().count
                    press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.5)
                    esc(app); await pause(1.5)
                    note("Esc drops it", text.string == before && !app.watcher.machine.isListening && app.history.all().count == kept)
                    // Shift+End still belongs to the app in front
                    text.setSelectedRange(NSRange(location: 0, length: 0))
                    press(119, down: true, flags: .maskShift); press(119, down: false, flags: .maskShift); await pause(0.4)
                    note("Shift+End is left alone", !app.watcher.machine.isListening)
                }
                if server != nil {
                    // Orders, in our own window
                    text.string = "one two three"
                    text.breakUndoCoalescing()
                    text.undoManager?.removeAllActions() // undoing what was typed before would crash: that text is gone
                    text.setSelectedRange(NSRange(location: 4, length: 3))
                    await say("Mic drop, make it loud")
                    _ = await wait(8) { text.string.contains("[") }
                    note("an order changes only the selected text", text.string == "one [TWO] three", text.string)
                    await pause(Typer.pasteTime + 0.3)
                    if text.undoManager?.canUndo == true { text.undoManager?.undo() }
                    await pause(0.2)
                    note("⌘Z brings the old text back", text.string == "one two three", text.string)
                    text.setSelectedRange(NSRange(location: 13, length: 0))
                    await say("Mic drop, make it loud")
                    _ = await wait(8) { text.string.contains("[") }
                    note("with nothing selected it changes the whole box", text.string == "[ONE TWO THREE]", text.string)
                    await pause(Typer.pasteTime + 0.3)
                    text.string = "four five"
                    text.setSelectedRange(NSRange(location: 9, length: 0))
                    await say("Mic drop, make it loud", holding: 1.4)
                    note("an order said while holding is not typed", text.string == "four five", text.string)
                    _ = await wait(8) { text.string.contains("[") }
                    note("letting go carries it out", text.string == "[FOUR FIVE]", text.string)
                    await pause(Typer.pasteTime + 0.3)
                }
                if server != nil {
                    // The two settings, by voice; then an ordinary dictation uses them
                    text.string = ""
                    await say("Mic drop, change both settings")
                    let changed = await wait(8) { app.choices.now == Choices(english: true, shortening: .strong) }
                    note("“mic drop” changes the settings", changed && text.string.isEmpty, "\(app.choices.now)")
                    await pause(0.5)
                    await say("Kal milte hain")
                    _ = await wait(8) { !text.string.isEmpty }
                    note("the next dictation uses them", text.string.hasSuffix("(English) (strong)"), text.string)
                    app.choices.now = Choices()
                    // Without history
                    let saved = app.history.all().count
                    app.choices.savesHistory = false
                    await pause(Typer.pasteTime + 0.3); text.string = ""
                    await say("Kal milte hain")
                    _ = await wait(8) { !text.string.isEmpty }
                    note("with history off it types but keeps nothing", saved > 0 && !text.string.isEmpty && app.history.all().count == saved, "\(saved) before, \(app.history.all().count) after")
                    app.choices.savesHistory = true
                    await pause(Typer.pasteTime + 0.3)
                }
                note("the clipboard is given back", NSPasteboard.general.string(forType: .string) == clipboard)
                }
                if server != nil, !onlyClipboard, let browser, gate.isOpen() { await tryBrowser(browser, app, note) }
                if !onlyBrowser {
                if !gate.stopped { bringToFront(ProcessInfo.processInfo.processIdentifier); window.makeKeyAndOrderFront(nil); _ = await wait(2) { NSApp.isActive } }
                note("test window is in front again", NSApp.isActive && window.isKeyWindow)
                if server != nil, !onlyPassword, !onlyClipboard { await tryShortcuts(app, text, note); await tryBoxes(app, text, note); await tryAlongAfterTap(app, text, note); await tryAlong(app, text, note); app.choices.listensInBoxes = false }
                app.openCard(); await pause(0.6)
                note("the card opens", app.card.model.isOpen && app.card.frame.height > 150, "\(app.card.frame.size)")
                note("and leaves the keyboard with the app in front", window.isKeyWindow)
                // ⌘Q goes straight to our own menu, so it can never quit another app
                let quit = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                            context: nil, characters: "q", charactersIgnoringModifiers: "q", isARepeat: false, keyCode: 12)!
                _ = NSApp.mainMenu?.performKeyEquivalent(with: quit); await pause(0.6)
                note("⌘Q closes the card", !app.card.model.isOpen)
                let kept = app.history.all().count
                app.openCard(); await pause(0.3); app.card.model.clear(); await pause(0.9)
                note("Clear deletes the history", (kept > 0 || onlyClipboard) && app.history.all().isEmpty && app.card.model.entries.isEmpty && !app.card.model.leaving, "\(kept) before")
                app.card.close(); await pause(0.3)
                gate.pid = nil // whatever is in front now: this one is dropped, so nothing is typed
                press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.6)
                note("End still works after ⌘Q", app.watcher.machine.isListening && app.note.model.state == .listening, state(app))
                esc(app); await pause(0.4)
                }
                }
            }
            if gate.stopped {
                app.watcher.cancel()
                await pause(Typer.pasteTime + 0.3)
                if let clipboard, NSPasteboard.general.string(forType: .string) != clipboard { app.typer.leaveOnClipboard(clipboard) }
                lines.append("STOPPED  \(gate.why), so the rest was not tested")
            }
            if case .message(let message, _) = app.note.model.state { lines.append("NOTE  last message: \(message)") }
            try? lines.joined(separator: "\n").write(to: report, atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(at: folder)
            NSApp.terminate(nil)
        }
    }

    /// ⌃⌘V opens the list, and a click types one of them. What is on the real clipboard is never kept.
    private func tryClipboard(_ app: AppController, _ text: NSTextView, _ note: @MainActor (String, Bool, String) -> Void) async {
        guard let v = KeyLayout.key(for: "v") else { note("the keyboard has a V", false, ""); return }
        func shortcut() async {
            let held: CGEventFlags = [.maskControl, .maskCommand]
            press(v, down: true, flags: held); press(v, down: false, flags: held); await pause(0.5)
        }
        let mine = NSPasteboard.general.string(forType: .string)
        app.typer.put(" ") // ours, so turning it on keeps nothing
        app.choices.keepsClipboard = true
        await pause(Typer.pasteTime + 0.8)
        note("macOS lets it read copies", app.clipboard.isAllowed, "\(NSPasteboard.general.accessBehavior.rawValue)")
        note("its own pastes aren't kept", app.clips.list().clips.isEmpty, "\(app.clips.list().clips.count) kept")
        try? app.clips.change { $0.add("copied, once\nand again", now: Date()) }
        text.string = "word"; text.setSelectedRange(NSRange(location: 4, length: 0))
        await shortcut()
        note("⌃⌘V opens the clipboard", app.card.model.isOpen && app.card.model.showsClips && app.card.model.clips.recent.count == 1, "\(app.card.model.clips.clips.count) shown")
        note("and types nothing", text.string == "word", text.string)
        await shortcut()
        note("⌃⌘V closes it again", !app.card.model.isOpen, "")
        await shortcut()
        if let clip = app.card.model.clips.recent.first { app.card.model.typeClip(clip.text) }
        _ = await wait(3) { text.string != "word" }
        note("a click types it exactly as it was copied", text.string == "wordcopied, once\nand again", text.string)
        note("and closes the card", !app.card.model.isOpen, "")
        await pause(Typer.pasteTime + 0.5)
        text.string = ""
        await shortcut()
        if let clip = app.card.model.clips.recent.first {
            app.card.model.edit(clip); await pause(0.4)
            note("editing takes the keyboard", app.card.hasKeyboard, "")
            app.card.model.draft = "edited"; app.card.model.saveEdit(); await pause(0.3)
            note("the edit is saved", app.clips.list().recent.map(\.text) == ["edited"] && app.card.model.editing == nil, "")
            app.card.model.typeClip("edited")
        }
        _ = await wait(3) { !text.string.isEmpty }
        note("after an edit it still lands in the box", text.string == "edited", text.string)
        await pause(Typer.pasteTime + 0.8)
        note("the clipboard is given back, and not kept", NSPasteboard.general.string(forType: .string) == mine && app.clips.list().clips.count == 1, "\(app.clips.list().clips.count) kept")
        app.choices.keepsClipboard = false
        text.string = ""
    }

    /// Talks for a moment, without a key.
    private func talk(_ words: String? = nil, for seconds: Double = 0.8) async {
        if let words, let server {
            var request = URLRequest(url: server.appendingPathComponent("hear"))
            request.httpMethod = "POST"
            _ = try? await URLSession.openAI.upload(for: request, from: Data(words.utf8))
        }
        voice.isTalking = true; await pause(seconds); voice.isTalking = false
    }

    private func whistle() async { voice.isWhistling = true; await pause(0.3); voice.isWhistling = false; await pause(0.75) }

    /// Listening by itself, in our own window.
    private func tryBoxes(_ app: AppController, _ text: NSTextView, _ note: @MainActor (String, Bool, String) -> Void) async {
        let words = "Let's meet on Wednesday at 6."
        func says(_ app: AppController) -> String { "ear \(app.ear.state), " + state(app) }
        text.string = ""
        await pause(0.5)
        note("it is off to begin with", !app.choices.listensInBoxes && !app.ear.isOn, "")
        app.choices.typesAlong = false // `tryAlong`
        let arrow = MochiPointer.arrowIsVisible // macOS hides it while someone types
        BoxWatcher.looksAtItself = true
        app.choices.listensInBoxes = true
        note("the cursor in a box is enough", await wait(3) { app.ear.state == .quiet }, says(app))
        note("Mochi is there, and the arrow is as it was", app.pointer.isShown && app.pointer.isOnScreen && MochiPointer.arrowIsVisible == arrow, "before \(arrow as Any), now \(MochiPointer.arrowIsVisible as Any)")
        let kept = app.history.all().count
        await pause(1.2)
        note("while nobody talks nothing is kept or typed", app.history.all().count == kept && text.string.isEmpty, says(app))
        voice.isTalking = true; await pause(0.8)
        note("it hears someone talk", app.ear.state == .talking, says(app))
        note("nothing is typed meanwhile", text.string.isEmpty, text.string)
        voice.isTalking = false
        let start = Date()
        let typed = await wait(5) { !text.string.isEmpty }
        let took = Date().timeIntervalSince(start)
        note("a second of silence, and the words are typed", typed && text.string == words && took > 0.9, String(format: "%.2f s after the last word: ", took) + text.string)
        note("it goes on listening", app.ear.state == .quiet && app.pointer.isShown, says(app))
        await talk()
        _ = await wait(5) { text.string.count > words.count }
        note("the next words follow, with a space", text.string == words + " " + words, text.string)
        await pause(Typer.pasteTime + 0.3)
        let before = words + " " + words, count = app.history.all().count // `text.string` itself would change along with the box
        voice.isTalking = true; await pause(1) // a voice is noticed after a quarter to two thirds of a second
        press(53, down: true); press(53, down: false); await pause(0.3); voice.isTalking = false; await pause(1.6)
        note("Esc drops it", text.string == before && !app.ear.isOn && app.history.all().count == count, says(app))
        await again(app)
        press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.15)
        note("one press of the shortcut turns it off, and that is a mic drop", !app.ear.isOn && !app.watcher.machine.isListening && app.pointer.isFalling, says(app) + ", falling \(app.pointer.isFalling)")
        await pause(1.5)
        note("it stays off, though the cursor is still there", !app.ear.isOn && !app.pointer.isShown, says(app))
        press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.6)
        note("the next press calls it back", await wait(2) { app.ear.state == .quiet } && !app.watcher.machine.isListening && !app.choices.isDropped, says(app))
        voice.isTalking = true; await pause(1)
        press(119, down: true); await pause(0.9); press(119, down: false); voice.isTalking = false
        note("also in the middle of words, and when it is held", !app.ear.isOn && !app.watcher.machine.isListening && !app.pointer.isShown, says(app))
        _ = await wait(5) { text.string.count > before.count }
        note("what was said until then is typed", text.string == before + " " + words, text.string)
        await pause(Typer.pasteTime)
        text.string = before; text.setSelectedRange(NSRange(location: before.utf16.count, length: 0))
        await again(app)
        app.openCard(); await pause(0.5)
        note("the card ends it", app.card.model.isOpen && !app.ear.isOn, says(app))
        app.card.close()
        note("without the card it is back by itself", await wait(2) { app.ear.state == .quiet }, says(app))
        await talk("Mic drop, make it loud")
        _ = await wait(6) { text.string.contains("[") }
        note("an order works without a key too", text.string == "[" + before.uppercased() + "]", text.string)
        await pause(Typer.pasteTime + 0.3)
        text.string = ""
        await whistle()
        note("whistling does nothing as long as it is off", text.string.isEmpty, "\(text.string.utf16.count)")
        app.choices.whistleSends = true
        _ = await wait(3) { app.ear.state == .quiet && app.whistler.isOn }
        voice.isTalking = true; await pause(0.9); voice.isTalking = false
        await whistle()
        note("a whistle right after the words: they are typed first, then Return", await wait(4) { text.string == words + "\n" }, text.string.debugDescription)
        await pause(1.4)
        note("and only once", text.string == words + "\n", text.string.debugDescription)
        await whistle(); await whistle()
        note("two whistles right after each other are two", await wait(2) { text.string == words + "\n\n\n" }, text.string.debugDescription)
        app.choices.whistleSends = false
        app.choices.listensInBoxes = false
        note("turned off, it stops", !app.ear.isOn, says(app))
        await pause(0.4)
    }

    /// Turned off and on, as our own window gets no clicks here.
    private func again(_ app: AppController) async {
        app.choices.listensInBoxes = false
        app.choices.listensInBoxes = true
        _ = await wait(3) { app.ear.state == .quiet }
    }

    /// The same where most people write: a page in Chrome, with real keys and a real click.
    private func tryBoxes(in pid: pid_t, _ app: AppController, _ note: @MainActor (String, Bool, String) -> Void) async {
        let element = AXUIElementCreateApplication(pid), words = "Let's meet on Wednesday at 6."
        func title() -> String {
            guard let window = ScreenReader.attribute(kAXFocusedWindowAttribute, of: element) else { return "" }
            return ScreenReader.string(kAXTitleAttribute, of: window as! AXUIElement) ?? ""
        }
        func next(_ name: String) async {
            for _ in 0..<3 where !title().hasPrefix(name + " =") {
                press(100, down: true); press(100, down: false)
                if await wait(1.5, for: { title().hasPrefix(name + " =") }) { break }
            }
            if !title().hasPrefix(name + " =") { note("Chrome: \(name)", false, "page didn't move: \(title())") }
        }
        bringToFront(pid)
        guard await wait(6, for: { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid && title().contains("ready") }) else {
            note("Chrome opens the test page", false, title()); return
        }
        gate.pid = pid
        app.choices.typesAlong = false
        app.choices.listensInBoxes = true
        await pause(1)
        note("Chrome: no box, so it doesn't listen", !app.ear.isOn, "\(app.ear.state)")
        await next("box")
        note("Chrome: it listens in a box", await wait(5) { app.ear.state == .quiet }, "\(app.ear.state)")
        await talk()
        note("Chrome: the words are typed after the pause", await wait(5) { title() == "box = one two three " + words }, title())
        await talk()
        note("Chrome: and the next ones", await wait(5) { title() == "box = one two three " + words + " " + words }, title())
        note("Chrome: it still listens", app.ear.state == .quiet, "\(app.ear.state)")
        await pause(Typer.pasteTime)
        press(7, down: true); press(7, down: false)
        voice.isTalking = true
        for _ in 0..<6 { press(7, down: true); press(7, down: false); await pause(0.2) }
        note("Chrome: whoever types isn't talking to the box", app.ear.state == .quiet && title().hasSuffix("xxxxxxx"), "\(app.ear.state), \(title())")
        note("Chrome: a moment after the last letter it hears again", await wait(3) { app.ear.state == .talking }, "\(app.ear.state)")
        voice.isTalking = false
        note("Chrome: and types", await wait(5) { title().hasSuffix("xxxxxxx " + words) }, title())
        await pause(Typer.pasteTime)
        press(119, down: true); await pause(0.08); press(119, down: false); await pause(1.5)
        note("Chrome: the shortcut turns it off, and it stays off", !app.ear.isOn && !app.watcher.machine.isListening, "\(app.ear.state)")
        await click(in: pid); await pause(1)
        note("Chrome: also after a click into the box", !app.ear.isOn, "\(app.ear.state)")
        await click(in: pid, below: 340); await pause(1.2)
        note("Chrome: in another chat", !app.ear.isOn && app.boxes.box != nil, "\(app.ear.state)")
        gate.pid = nil; bringToFront(ProcessInfo.processInfo.processIdentifier); await pause(1.2)
        note("Chrome: and in another app", !app.ear.isOn && app.boxes.box?.app == ProcessInfo.processInfo.processIdentifier, "\(app.ear.state)")
        bringToFront(pid); await pause(1.2); gate.pid = pid
        note("Chrome: and back in this one", !app.ear.isOn && app.boxes.box?.app == pid, "\(app.ear.state)")
        press(119, down: true); await pause(0.08); press(119, down: false)
        note("Chrome: one press calls it back", await wait(2) { app.ear.state == .quiet } && !app.watcher.machine.isListening, "\(app.ear.state)")
        // Something else is clicked, and the page leaves the cursor in the box
        await click(in: pid, below: 230)
        note("Chrome: a click next to the box ends it, though the cursor stays there", await wait(1.5) { !app.ear.isOn }, "\(app.ear.state)")
        await pause(1)
        note("Chrome: and it stays off then", !app.ear.isOn, "\(app.ear.state)")
        await click(in: pid)
        note("Chrome: a click into the box starts it once more", await wait(2) { app.ear.state == .quiet }, "\(app.ear.state)")
        await click(in: pid, below: 340)
        note("Chrome: a click that opens another chat in the same box", await wait(1) { !app.ear.isOn }, "\(app.ear.state)")
        note("Chrome: starts it there by itself", await wait(2) { app.ear.state == .quiet }, "\(app.ear.state)")
        // From one box into another in the middle of a sentence
        let mine = NSPasteboard.general.string(forType: .string)
        NSPasteboard.general.clearContents()
        voice.isTalking = true; await pause(0.6)
        await next("part of a box"); await next("rich box"); voice.isTalking = false
        note("Chrome: said in one box, never typed into another, but copied", await wait(5) { NSPasteboard.general.string(forType: .string) == words } && title() == "rich box = one two three", title())
        NSPasteboard.general.clearContents()
        if let mine { NSPasteboard.general.setString(mine, forType: .string) }
        note("Chrome: it listens in the other one", await wait(4) { app.ear.state == .quiet }, "\(app.ear.state)")
        await talk()
        note("Chrome: and types there", await wait(5) { title() == "rich box = one two three " + words }, title())
        await pause(Typer.pasteTime)
        for name in ["part of a rich box", "page"] { await next(name) }
        note("Chrome: out of the box it stops", await wait(3) { !app.ear.isOn }, "\(app.ear.state)")
        for name in ["to the clipboard", "empty box", "password"] { await next(name) }
        await pause(1.2)
        note("Chrome: never in a password box", !app.ear.isOn && IsSecureEventInputEnabled(), "\(app.ear.state)")
        app.choices.listensInBoxes = false
        // Only the whistle, while somebody types
        app.choices.whistleSends = true
        for name in ["another box", "other box", "first box", "second password"] { await next(name) }
        await pause(1)
        note("Chrome: no whistle in a password box either", !app.whistler.isOn, "")
        for name in ["last box", "no box"] { await next(name) }
        note("Chrome: nor outside a box", await wait(2) { !app.whistler.isOn }, "")
        await next("chat")
        note("Chrome: it waits for a whistle in a box", await wait(4) { app.whistler.isOn } && !app.ear.isOn, "")
        press(7, down: true); press(7, down: false); await pause(0.8)
        note("Chrome: also while somebody types", app.whistler.isOn && title() == "chat = x", title())
        voice.isTalking = true; await pause(1.2); voice.isTalking = false; await pause(0.6)
        note("Chrome: talking sends nothing", title() == "chat = x", title())
        await whistle()
        note("Chrome: a whistle sends what is in the box", await wait(2) { title() == "chat = (sent: x)" }, title())
        await pause(1.2)
        note("Chrome: once", title() == "chat = (sent: x)", title())
        for (at, letter) in [CGKeyCode(16), 6, 7].enumerated() { // y, z, x
            press(letter, down: true); press(letter, down: false); await pause(0.6)
            await whistle()
            note("Chrome: and message \(at + 2) too", await wait(2) { title() == "chat = (sent: " + ["x", "y", "z", "x"].prefix(at + 2).joined(separator: " | ") + ")" }, title())
        }
        await click(in: pid, below: 230)
        note("Chrome: a click next to the box ends this too", await wait(1.5) { !app.whistler.isOn }, "")
        app.choices.whistleSends = false
        await switchQuickly(pid, app, note)
        guard !onlyBoxes else { return }
        bringToFront(pid); await pause(0.5)
        await tryAlong(in: pid, app, note)
        press(100, down: true); press(100, down: false); await pause(0.5)
    }

    /// The shortcut is tapped, with "Type while I talk" on and listening by itself off.
    private func tryAlongAfterTap(_ app: AppController, _ text: NSTextView, _ note: @MainActor (String, Bool, String) -> Void) async {
        let words = "Let's meet on Wednesday at 6."
        func tap() async { press(119, down: true); await pause(0.08); press(119, down: false) }
        func end() { text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0)) }
        BoxWatcher.looksAtItself = true
        app.choices.listensInBoxes = false
        app.choices.typesAlong = true
        app.choices.fixesAtPause = true
        text.string = "Hi."; end()
        try? app.history.clear()
        await tap()
        note("after a tap the words are written while they are said", await wait(4) { text.string.hasPrefix("Hi. um so let's") } && app.note.model.state == .listening, text.string)
        note("at a pause they are put right, and it goes on listening", await wait(5) { text.string == "Hi. " + words } && app.watcher.machine.isListening, text.string)
        await tap()
        note("the next tap ends it", await wait(6) { app.note.model.state == .hidden } && text.string == "Hi. " + words && !app.watcher.machine.isListening, text.string)
        note("and it is one entry in History", app.history.all().count == 1 && app.history.all().first?.cleaned == words, "\(app.history.all().count)")
        await pause(Typer.pasteTime + 0.3)
        text.string = "Hi."; end(); let kept = app.history.all().count
        await tap()
        _ = await wait(4) { text.string.contains("um so") }
        esc(app)
        note("Esc takes it away again", await wait(3) { text.string.trimmingCharacters(in: .whitespaces) == "Hi." } && app.history.all().count == kept, text.string)
        await pause(Typer.pasteTime + 0.3)
        app.choices.typesAlong = false
        text.string = ""
        await tap(); await pause(1.5)
        note("with the switch off, a tap writes nothing until it is over", text.string.isEmpty && app.watcher.machine.isListening, text.string)
        await tap()
        note("and all of it then", await wait(6) { text.string == words }, text.string)
        await pause(Typer.pasteTime + 0.3)
        await tryReturn(app, text, note)
        app.choices.fixesAtPause = false
        text.string = ""
    }

    /// Return ends the talking, and comes after the last words. In a text view it is a new line.
    private func tryReturn(_ app: AppController, _ text: NSTextView, _ note: @MainActor (String, Bool, String) -> Void) async {
        let words = "Let's meet on Wednesday at 6."
        func tap() async { press(119, down: true); await pause(0.08); press(119, down: false) }
        func enter(_ flags: CGEventFlags = []) { press(36, down: true, flags: flags); press(36, down: false, flags: flags) }
        func isOver() -> Bool { !app.watcher.machine.isListening && app.note.model.state == .hidden }
        text.string = ""
        await tap(); await pause(1)
        enter(); await pause(0.1)
        note("Return ends the talking at once", !app.watcher.machine.isListening && !app.pointer.isOnScreen || app.note.model.state == .writing, state(app))
        note("and comes once, after the words", await wait(6) { text.string == words + "\n" && isOver() }, text.string)
        await pause(Typer.pasteTime + 0.3)
        app.choices.typesAlong = true
        text.string = "Hi."; text.setSelectedRange(NSRange(location: 3, length: 0)); try? app.history.clear()
        await tap()
        _ = await wait(4) { text.string.hasPrefix("Hi. um so let's") }
        enter()
        note("while the words are typed along, the last ones come before it", await wait(6) { text.string == "Hi. " + words + "\n" && isOver() }, text.string)
        note("and what was said is in History once", app.history.all().count == 1 && app.history.all().first?.cleaned == words, "\(app.history.all().count)")
        await pause(Typer.pasteTime + 0.3)
        text.string = ""
        await tap()
        _ = await wait(8) { text.string == words }
        await pause(0.5)
        let pressed = Date()
        enter()
        let came = await wait(4) { text.string == words + "\n" }
        note("after a pause it goes through right away", came, String(format: "%.2f s", Date().timeIntervalSince(pressed)))
        await pause(Typer.pasteTime + 0.3)
        text.string = ""
        app.choices.typesAlong = false
        await tap(); await pause(0.7)
        enter(.maskShift); await pause(0.2)
        note("with ⇧ it is a new line, and the talking goes on", app.watcher.machine.isListening && !text.string.isEmpty, state(app))
        esc(app); await pause(Typer.pasteTime + 0.3)
        text.string = ""
        enter(); await pause(0.2)
        note("when nobody talks, Return is only Return", text.string == "\n" && app.note.model.state != .writing, state(app))
        text.string = ""
        app.choices.whistleSends = true
        _ = await wait(3) { app.whistler.isOn }
        await tap(); await pause(1)
        await whistle()
        note("a whistle ends the talking too", !app.watcher.machine.isListening, state(app))
        note("and presses Return once, after the words", await wait(6) { text.string == words + "\n" && isOver() }, text.string)
        app.choices.whistleSends = false
        await pause(Typer.pasteTime + 0.3)
    }

    /// What is said is written along, and put right at the pause. In our own window, where words are pasted.
    private func tryAlong(_ app: AppController, _ text: NSTextView, _ note: @MainActor (String, Bool, String) -> Void) async {
        let words = "Let's meet on Wednesday at 6.", said = "um so let's meet on Tuesday, no, Wednesday at six"
        func end() { text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0)) }
        func isDone(_ whole: String) async -> Bool { await wait(5) { text.string == whole } }
        text.string = ""
        try? app.history.clear()
        press(100, down: true); press(100, down: false) // nobody may have touched the Mac for five minutes, and then it is off
        BoxWatcher.looksAtItself = true
        app.choices.typesAlong = true
        app.choices.fixesAtPause = true
        app.choices.listensInBoxes = true
        _ = await wait(3) { app.ear.state == .quiet }
        voice.isTalking = true
        note("the words are written while they are said", await wait(3) { text.string.hasPrefix("um so let's meet") } && app.ear.state == .talking, text.string)
        await pause(1); voice.isTalking = false
        let live = String(text.string), start = Date()
        note("at the pause the whole sentence is put right", await isDone(words), "\(live) → " + text.string + String(format: " (%.1f s)", Date().timeIntervalSince(start)))
        await talk(for: 1.6)
        note("what follows is put right together with it", await isDone(words + " " + words), text.string)
        await pause(0.3)
        note("and is one entry in History", app.history.all().count == 1 && app.history.all().first?.cleaned == words + " " + words && app.history.all().first?.raw == said + " " + said, "\(app.history.all().count)")
        // Somebody writes something of their own behind it
        await pause(Typer.pasteTime)
        let mine = words + " " + words + " And mine, um"
        text.string = mine; end()
        await talk(for: 1.6)
        note("what somebody wrote by hand stays as it is", await isDone(mine + " " + words), text.string)
        await pause(Typer.pasteTime)
        // The cursor goes somewhere else in the middle of words
        text.string = "one two"; end()
        voice.isTalking = true
        _ = await wait(3) { text.string.contains("um so") }
        text.setSelectedRange(NSRange(location: 0, length: 0)); await pause(0.4); voice.isTalking = false
        note("the cursor went away: it is put right where it stands", await isDone("one two " + words), text.string)
        await pause(0.4)
        note("and the cursor stays where it went", text.selectedRange() == NSRange(location: 0, length: 0), "\(text.selectedRange())")
        await pause(Typer.pasteTime)
        text.string = "one two"; end(); let kept = app.history.all().count
        voice.isTalking = true
        _ = await wait(3) { text.string.contains("um so") }
        app.watcher.onEsc?(); await pause(0.4); voice.isTalking = false
        note("Esc takes it away again", await wait(3) { text.string.trimmingCharacters(in: .whitespaces) == "one two" } && app.history.all().count == kept && !app.ear.isOn, text.string)
        await pause(Typer.pasteTime)
        // Another language, written in English
        app.choices.now.english = true
        text.string = ""
        await again(app)
        await say(along: "कल की meeting cancel कर दो, मैं नहीं आ पाऊँगा")
        voice.isTalking = true
        note("a phrase in Hindi is written in English while the next one is said", await wait(4) { text.string.hasPrefix("In English: meeting cancel") }, text.string)
        voice.isTalking = false
        note("and put right at the pause", await isDone(words + " (English)"), text.string)
        await pause(Typer.pasteTime)
        app.choices.now.english = false
        app.choices.fixesAtPause = false
        text.string = ""
        await talk(for: 0.8)
        note("without the fix it stays as it was said", await isDone(said), text.string)
        await pause(1.5)
        note("and nothing comes twice", text.string == said, text.string)
        app.choices.fixesAtPause = true
        await pause(Typer.pasteTime)
        text.string = "make this loud"; end()
        await say(along: "Mic drop, make it loud")
        await talk(for: 1)
        note("an order is not written along", await wait(5) { text.string == "[MAKE THIS LOUD]" }, text.string)
        await pause(Typer.pasteTime + 0.3)
        text.string = ""
        app.choices.listensInBoxes = false
    }

    /// What the pretend OpenAI hears next.
    private func say(along words: String) async {
        guard let server else { return }
        var request = URLRequest(url: server.appendingPathComponent("hear"))
        request.httpMethod = "POST"
        _ = try? await URLSession.openAI.upload(for: request, from: Data(words.utf8))
    }

    /// The same in Chrome, where words are typed: in a plain box, in one like those of chat apps, and in one whose label changes.
    private func tryAlong(in pid: pid_t, _ app: AppController, _ note: @MainActor (String, Bool, String) -> Void) async {
        let element = AXUIElementCreateApplication(pid), words = "Let's meet on Wednesday at 6."
        func title() -> String {
            guard let window = ScreenReader.attribute(kAXFocusedWindowAttribute, of: element) else { return "" }
            return ScreenReader.string(kAXTitleAttribute, of: window as! AXUIElement) ?? ""
        }
        func next(_ name: String) async {
            for _ in 0..<3 where !title().hasPrefix(name + " =") {
                press(100, down: true); press(100, down: false)
                if await wait(1.5, for: { title().hasPrefix(name + " =") }) { break }
            }
            if !title().hasPrefix(name + " =") { note("Chrome: \(name)", false, "page didn't move: \(title())") }
        }
        bringToFront(pid)
        guard await wait(6, for: { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid && !title().isEmpty }) else {
            note("Chrome opens the test page", false, title()); return
        }
        gate.pid = pid
        app.choices.typesAlong = true
        app.choices.fixesAtPause = true
        app.choices.listensInBoxes = true
        for name in ["plain", "styled"] {
            await next(name)
            _ = await wait(5) { app.ear.state == .quiet }
            voice.isTalking = true
            note("Chrome, \(name): written while it is said", await wait(4) { title().hasPrefix(name + " = mine first um so let's meet") } && app.ear.state == .talking, title())
            await pause(0.8); voice.isTalking = false
            note("Chrome, \(name): put right at the pause", await wait(5) { title() == name + " = mine first " + words }, title())
            await talk(for: 1.6)
            note("Chrome, \(name): together with what follows", await wait(5) { title() == name + " = mine first " + words + " " + words }, title())
            await pause(0.5)
            press(7, down: true); press(7, down: false); await pause(1.2) // x
            await talk(for: 1.6)
            note("Chrome, \(name): what was typed by hand stays", await wait(6) { title() == name + " = mine first " + words + " " + words + "x " + words }, title())
            await pause(0.5)
            // The cursor goes to the beginning of the line in the middle of words: ⌘←. The text is longer than one line
            voice.isTalking = true
            _ = await wait(4) { title().contains("x " + words + " um so") }
            press(123, down: true, flags: .maskCommand); press(123, down: false, flags: .maskCommand); await pause(0.5); voice.isTalking = false
            note("Chrome, \(name): the cursor went away, and it is put right where it stands", await wait(6) { title() == name + " = mine first " + words + " " + words + "x " + words + " " + words }, title())
            await pause(0.8)
            press(7, down: true); press(7, down: false)
            note("Chrome, \(name): and the cursor stays where it went", await wait(1) { title().filter { $0 == "x" }.count == 2 } && title().hasSuffix(" " + words), title())
            await pause(1)
        }
        await next("chat again")
        app.choices.whistleSends = true
        _ = await wait(5) { app.ear.state == .quiet && app.whistler.isOn }
        var heard: [String] = []
        let send = app.whistler.onWhistle
        app.whistler.onWhistle = { heard.append("\(app.ear.state)"); send() }
        for count in 1...4 {
            voice.isTalking = true; await pause(1.6); voice.isTalking = false
            await pause(0.15) // from talking to whistling, a mouth takes a moment
            await whistle()
            let sent = Array(repeating: words, count: count).joined(separator: " | ")
            note("Chrome: a whistle right after the words waits until they are right, message \(count)", await wait(6) { title().hasSuffix("= (sent: " + sent + ")") || title().hasSuffix(" | " + sent + ")") }, title() + ", whistles heard: \(heard)")
            await pause(0.5)
        }
        app.whistler.onWhistle = send
        app.choices.whistleSends = false
        app.choices.listensInBoxes = false
    }

    /// Back and forth between our window and Chrome, faster than they answer. Both have the cursor in a box.
    private func switchQuickly(_ pid: pid_t, _ app: AppController, _ note: @MainActor (String, Bool, String) -> Void) async {
        guard gate.isOpen() else { return }
        let ours = ProcessInfo.processInfo.processIdentifier
        app.choices.listensInBoxes = true
        gate.pid = nil
        for (turn, last) in [pid, ours, pid].enumerated() {
            var next = last == pid ? ours : pid
            for seconds in [0.05, 0.3, 0.12, 0.6, 0.2, 0.35, 0.08, 0.45] + [Double.random(in: 0.05...0.7), .random(in: 0.05...0.7)] {
                bringToFront(next); await pause(seconds)
                next = next == pid ? ours : pid
            }
            bringToFront(last)
            guard await wait(2, for: { NSWorkspace.shared.frontmostApplication?.processIdentifier == last }) else { gate.stopped = true; return }
            let start = Date(), hears = await wait(3) { app.ear.state == .quiet && app.boxes.box?.app == last }
            note("after switching ten times it listens in the \(last == pid ? "browser" : "window"), round \(turn + 1)", hears, String(format: "%.1f s, ", Date().timeIntervalSince(start)) + "\(app.ear.state)")
            voice.isTalking = true
            note("and hears", await wait(2) { app.ear.state == .talking }, "\(app.ear.state)")
            await press53(app)
        }
        app.choices.listensInBoxes = false
        gate.pid = pid
    }

    /// Esc, so nothing is typed. The switch turns it on again.
    private func press53(_ app: AppController) async {
        app.watcher.onEsc?()
        voice.isTalking = false
        await pause(0.7)
        await again(app)
    }

    /// A real click in the middle of the box with the cursor, or this far below it. The pointer goes back to where it was.
    private func click(in pid: pid_t, below: CGFloat = 0) async {
        guard gate.isOpen(), let focus = await ScreenReader.place(in: pid).focus,
              let place = ScreenReader.attribute(kAXPositionAttribute, of: focus), let area = ScreenReader.attribute(kAXSizeAttribute, of: focus) else { return }
        var corner = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(place as! AXValue, .cgPoint, &corner); AXValueGetValue(area as! AXValue, .cgSize, &size)
        let mouse = CGEvent(source: nil)?.location ?? .zero, middle = CGPoint(x: corner.x + size.width / 2, y: corner.y + size.height / 2 + below)
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: CGEventSource(stateID: .privateState), mouseType: type, mouseCursorPosition: middle, mouseButton: .left)?.post(tap: .cgSessionEventTap)
            await pause(0.05)
        }
        CGWarpMouseCursorPosition(mouse)
    }

    /// Picks other keys as the shortcut, with real presses, and uses them.
    private func tryShortcuts(_ app: AppController, _ text: NSTextView, _ note: @MainActor (String, Bool, String) -> Void) async {
        func pick(_ press: () async -> Void) async {
            app.openCard(); await pause(0.4); app.startPicking(); await pause(0.2)
            await press(); await pause(0.3)
        }
        func option(_ down: Bool) { press(61, down: down, flags: down ? CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40) : []) }

        await pick { self.press(0, down: true); self.press(0, down: false) }
        note("a letter alone can't be the shortcut", app.choices.shortcut == .end && app.card.model.picking && app.card.model.pickNote != nil, app.card.model.pickNote ?? "")
        press(49, down: true, flags: .maskAlternate); press(49, down: false, flags: .maskAlternate); await pause(0.3)
        note("⌥ Space can", app.choices.shortcut.name == "⌥ Space" && !app.card.model.picking && !app.watcher.machine.isListening, app.choices.shortcut.name)
        app.card.close(); text.string = ""; await pause(0.3)
        press(49, down: true, flags: .maskAlternate); await pause(0.08); press(49, down: false, flags: .maskAlternate); await pause(0.6)
        note("⌥ Space listens, and types no space", app.watcher.machine.isListening && text.string.isEmpty, state(app))
        esc(app); await pause(1.2)

        await pick { option(true); await self.pause(0.05); option(false) }
        note("Right ⌥ alone can", app.choices.shortcut.name == "Right ⌥", app.choices.shortcut.name)
        app.card.close(); await pause(0.3)
        option(true); await pause(0.05); option(false); await pause(0.6)
        note("Right ⌥ listens", app.watcher.machine.isListening, state(app))
        esc(app); await pause(1.2)
        option(true); await pause(0.04); press(0, down: true, flags: .maskAlternate); press(0, down: false, flags: .maskAlternate); await pause(0.04); option(false); await pause(0.4)
        note("Right ⌥ with a letter still writes å", !app.watcher.machine.isListening && text.string == "å", text.string)

        await pick { self.press(119, down: true); self.press(119, down: false) }
        note("End can be picked again", app.choices.shortcut == .end && !app.watcher.machine.isListening, app.choices.shortcut.name)
        app.card.close(); await pause(0.3)
    }

    /// Every kind of box on tools/boxes.html, in the order the page has them.
    private func tryBrowser(_ pid: pid_t, _ app: AppController, _ note: @MainActor (String, Bool, String) -> Void) async {
        let element = AXUIElementCreateApplication(pid)
        func title() -> String {
            guard let window = ScreenReader.attribute(kAXFocusedWindowAttribute, of: element) else { return "" }
            return ScreenReader.string(kAXTitleAttribute, of: window as! AXUIElement) ?? ""
        }
        bringToFront(pid)
        guard await wait(6, for: { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid && title().contains("ready") }) else {
            note("Chrome opens the test page", false, title()); return
        }
        gate.pid = pid
        let clipboard = NSPasteboard.general
        let mine = clipboard.string(forType: .string)
        let cases: [(name: String, words: String, shows: String, copied: String?)] = [
            ("box", "Mic drop, make it loud", "[ONE TWO THREE]", nil),
            ("part of a box", "Mic drop, make it loud", "one [TWO] three", nil),
            ("rich box", "Mic drop, make it loud", "[ONE TWO THREE]", nil),
            ("part of a rich box", "Mic drop, make it loud", "one [TWO] three", nil),
            ("page", "Mic drop, make it loud", "Words on a page.", "[WORDS]"),
            ("to the clipboard", "Mic drop, put it in my clipboard", "one two three", "[TWO]"),
            ("empty box", "Mic drop, write something", "[NEW TEXT]", nil),
            ("password", "Mic drop, make it loud", "hidden", nil)]
        for (name, words, shows, copied) in cases where !onlyPassword || name == "password" {
            guard gate.isOpen() else { return }
            // F8: the next box
            for _ in cases where !title().contains(name + " =") {
                press(100, down: true); press(100, down: false)
                if await wait(onlyPassword ? 0.4 : 2, for: { title().contains(name + " =") }) { break }
            }
            guard title().contains(name + " =") else { note("Chrome: \(name)", false, "page didn't move: \(title())"); return }
            await pause(0.3)
            // A Chrome that was just opened takes two seconds to tell about its boxes, longer than this short sentence
            if name == "box" { for _ in 0..<5 { if await ScreenReader.place(in: pid).isBox { break } } }
            if name == "password" { await tap(); await tap() } else { await say(words) } // there End does nothing, so nothing is heard
            _ = await wait(6) { if case .message = app.note.model.state { return true }; return name == "empty box" && title().contains("[") }
            await pause(0.4)
            let done = title().contains(name + " = " + shows), clip = clipboard.string(forType: .string)
            if name == "password" { note("macOS keeps End from us in a password box", !app.watcher.machine.isListening && IsSecureEventInputEnabled(), "") }
            note("Chrome: \(name)", done && (copied == nil || clip == copied), title() + (copied == nil ? "" : " | copied \(clip ?? "nothing")"))
            await pause(Typer.pasteTime)
            if name.hasPrefix("part of") {
                if gate.isOpen() { Typer.press("z") }
                await pause(0.4)
                note("Chrome: \(name), ⌘Z brings it back", title().contains(name + " = one two"), title())
            }
            if copied == nil { note("Chrome: \(name), clipboard given back", clipboard.string(forType: .string) == mine, "") }
            else { clipboard.clearContents(); if let mine { clipboard.setString(mine, forType: .string) } }
        }
        press(100, down: true); press(100, down: false) // out of the password box, into another one
        note("Chrome: another box", await wait(2) { title().contains("another box =") }, title())
        let start = Date()
        let off = await wait(4) { !IsSecureEventInputEnabled() }
        note("macOS gives the keys back after the password box", off, String(format: "%.1f s, ", Date().timeIntervalSince(start)) + state(app))
        await pause(0.3)
        let before = app.history.all().count
        press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.7)
        note("End works again after the password box", app.watcher.machine.isListening && app.note.model.state == .listening, state(app))
        note("Chrome: what is said is in History from the start", app.history.all().count == before + 1 && app.history.all().first?.status == .recording, "\(before) before, \(app.history.all().count) now")
        esc(app); await pause(1.3)
        note("Chrome: and gone after Esc", app.history.all().count == before && !app.watcher.machine.isListening, "\(before) before, \(app.history.all().count) now")

        // It starts in one box, and the cursor is in another one when it is written
        func next(_ name: String) async {
            press(100, down: true); press(100, down: false)
            if !(await wait(3, for: { title().contains(name + " =") })) { note("Chrome: \(name)", false, "page didn't move: \(title())") }
            await pause(0.4)
        }
        let words = "Let's meet on Wednesday at 6."
        clipboard.clearContents()
        await tap(); await next("other box"); await tap()
        note("Chrome: not into another box, but copied", await wait(6) { clipboard.string(forType: .string) == words } && title().hasPrefix("other box = other"), title())
        await pause(0.5); clipboard.clearContents()
        await next("first box"); await tap(); await next("second password"); await tap()
        note("in a password box macOS keeps End from us, and it still listens", IsSecureEventInputEnabled() && app.watcher.machine.isListening, state(app))
        if gate.isOpen(), app.watcher.machine.isListening { app.iconClicked() }
        note("a click on the icon ends it there", await wait(1) { !app.watcher.machine.isListening }, state(app))
        note("Chrome: not into the password box, but copied", await wait(6) { clipboard.string(forType: .string) == words } && title().hasPrefix("second password = hidden"), title())
        await pause(0.5); clipboard.clearContents()
        // Straight out of a password box, onto the page, Chrome goes on blocking the keys
        await next("last box"); _ = await wait(4) { !IsSecureEventInputEnabled() }; await next("no box")
        await tap(); let heard = app.watcher.machine.isListening; await tap()
        let kept = await wait(6) { clipboard.string(forType: .string) == words }
        note("without a box the words stay on the clipboard", heard && kept, "heard \(heard), " + title() + ", " + state(app))
        await pause(Typer.pasteTime + 0.3)
        clipboard.clearContents(); if let mine { clipboard.setString(mine, forType: .string) }
        if gate.isOpen() { gate.pid = ProcessInfo.processInfo.processIdentifier }
    }

    /// Asked through Accessibility: an app in the back may not push itself to the front any more.
    private func bringToFront(_ pid: pid_t) {
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    private func state(_ app: AppController) -> String {
        "keys blocked \(IsSecureEventInputEnabled()), watching \(app.watcher.isRunning), listening \(app.watcher.machine.isListening), state \(app.note.model.state)"
    }

    /// Only while listening: then the app takes it, and no other app sees it.
    private func esc(_ app: AppController) {
        guard app.watcher.machine.isListening else { return }
        press(53, down: true); press(53, down: false)
    }

    /// Tap, talk, tap; the pretend server hears these words.
    private func say(_ words: String, holding: TimeInterval? = nil) async {
        guard let server else { return }
        var request = URLRequest(url: server.appendingPathComponent("hear"))
        request.httpMethod = "POST"
        _ = try? await URLSession.openAI.upload(for: request, from: Data(words.utf8))
        if let holding { press(119, down: true); await pause(holding); press(119, down: false); return }
        press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.6)
        press(119, down: true); await pause(0.08); press(119, down: false)
    }

    private func tap() async { press(119, down: true); await pause(0.08); press(119, down: false); await pause(0.7) }

    private func press(_ key: CGKeyCode, down: Bool, flags: CGEventFlags = []) {
        if down { guard gate.isOpen() else { return }; gate.held.insert(key) } else { guard gate.held.remove(key) != nil else { return } }
        if let watcher = gate.reserved, let name = [119: HotKeys.Name.talk, 53: .esc, 36: .enter][key], flags.isEmpty, watcher.wanted[name] != nil || !down {
            if !IsSecureEventInputEnabled() || !down { watcher.pressed(name, down: down, at: ProcessInfo.processInfo.systemUptime) }
            return
        }
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: key, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cgSessionEventTap) // from .cghidEventTap it arrives nowhere since macOS 27.3, unless all apps are allowed
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func wait(_ seconds: Double, for done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !gate.stopped { if done() { return true }; await pause(0.05) }
        return done()
    }
}
#endif
