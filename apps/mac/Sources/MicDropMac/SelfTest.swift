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
        var held: Set<CGKeyCode> = []
        /// Set when MicDrop is allowed for some apps only. macOS doesn't give keys pressed by a program to who reserved them, so
        /// End and Esc go straight to it. Whether the real ones arrive, only a finger can tell.
        weak var reserved: KeyWatcher?

        func isOpen() -> Bool {
            if let pid, NSWorkspace.shared.frontmostApplication?.processIdentifier != pid { stopped = true }
            return !stopped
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
    var setup: TestSetup { TestSetup(folder: folder, audio: audio, server: server, fakeKey: server == nil ? nil : FakeKey(), run: run) }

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
            if app.watcher.isRunning, NSApp.isActive {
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
                note("the arrow is back", !app.pointer.isShown && MochiPointer.arrowIsVisible == true)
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
                    text.string = "four"
                    text.setSelectedRange(NSRange(location: 4, length: 0))
                    await say("Let us go there now. Mic drop, make it loud", holding: 2)
                    note("while holding, only the words before an order are typed", text.string.hasPrefix("four Let us go") && !text.string.contains("drop"), text.string)
                    _ = await wait(8) { text.string.contains("[") }
                    note("and the order is about them too", text.string == "[FOUR LET US GO THERE NOW.]", text.string)
                    await pause(Typer.pasteTime + 0.3)
                    text.string = "one two"
                    text.setSelectedRange(NSRange(location: 7, length: 0))
                    await say("Mic drop")
                    _ = await wait(8) { app.note.model.state == .message(MacText.Order.empty, good: false) }
                    await say("make it loud")
                    _ = await wait(8) { text.string.contains("[") }
                    note("after “mic drop” alone, the next words are the order", text.string == "[ONE TWO]", text.string)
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
                if server != nil, !onlyPassword, !onlyClipboard { await tryShortcuts(app, text, note) }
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
            if gate.stopped {
                app.watcher.cancel()
                await pause(Typer.pasteTime + 0.3)
                if let clipboard, NSPasteboard.general.string(forType: .string) != clipboard { app.typer.leaveOnClipboard(clipboard) }
                lines.append("STOPPED  another window came in front, so the rest was not tested")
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
        if let watcher = gate.reserved, let name = [119: HotKeys.Name.talk, 53: .esc][key], flags.isEmpty, watcher.wanted[name] != nil || !down {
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
