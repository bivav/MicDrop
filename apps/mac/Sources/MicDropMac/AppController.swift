import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import DictationCore
import ServiceManagement
import SwiftUI

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    /// The longest a tap can listen, in case it is forgotten.
    static let longest: TimeInterval = 600

    static let realKey = KeychainStore(service: Bundle.main.bundleIdentifier ?? "com.bivav.micdrop.mac", accessGroup: nil)

    let watcher = KeyWatcher()
    let recorder = Recorder()
    let typer = Typer()
    let history: HistoryStore
    let clips: ClipboardStore
    let clipboard: ClipboardWatcher
    let secrets: SecretStore
    let folder: URL
    private var names: NamesFile { NamesFile(url: folder.appendingPathComponent("words.txt")) }
    private let test: TestSetup?
    let choices: ChoiceStore
    private let setup: SetupModel
    /// The words next to the pointer.
    let note = PointerNote()
    let card: Card
    let pointer = MochiPointer()
    private var following: Set<AnyCancellable> = []
    private var status: NSStatusItem?
    private var icon: (LineIcon, isChosen: Bool)?
    private var limit: Timer?
    private var talk = 0          // goes up with every recording, so a late answer of an older one is ignored
    private var jobs = 0
    private var lastJob: Task<Void, Never>?
    private var wasReady: Bool
    private var pickLimit: Timer?
    private var pickKeys: Any?
    private var live: LiveTyping?
    /// What is being recorded. It is in History from the start, so it is still there after a crash.
    private var recording: DictationRecord?
    /// The microphone went away while the user talked, so the end may be missing.
    private var wasCut = false
    /// Where the cursor was when the talking started.
    private var start: Task<Place?, Never>?
    /// macOS shows none of our windows, not even new ones. Only another start helps then.
    private(set) var isUnseen = false

    init(test: TestSetup?) {
        self.test = test
        folder = test?.folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MicDrop for Mac", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        history = HistoryStore(directory: Self.keptHere(folder.appendingPathComponent("History", isDirectory: true)))
        clips = ClipboardStore(directory: folder.appendingPathComponent("Clipboard", isDirectory: true))
        clipboard = ClipboardWatcher(store: clips, typer: typer)
        secrets = test?.fakeKey ?? Self.realKey
        choices = ChoiceStore(defaults: test == nil ? .standard : nil)
        setup = SetupModel(secrets: secrets)
        card = Card(choices: choices, setup: setup)
        wasReady = setup.isReady
        super.init()
        pointer.lands = { [weak self] again in if self?.test == nil { Thud.play(again: again) } }
        pointer.onRenew = { [weak self] in self?.note.renew(); self?.card.renew() }
        card.onRenew = { [weak self] in self?.note.renew(); self?.pointer.renew() }
        pointer.onUnseen = { [weak self] in self?.isUnseen = true; self?.watcher.timeUp() } // nobody would know that it still listens
        card.onUnseen = { [weak self] in self?.isUnseen = true }
    }

    /// What was said stays on this Mac, so it is left out of backups.
    static func keptHere(_ folder: URL) -> URL {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var place = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? place.setResourceValues(values)
        return folder
    }

    private var client: OpenAIClient {
        if let server = test?.server { return OpenAIClient(secrets: secrets, baseURL: server) }
        return OpenAIClient(secrets: secrets)
    }

    private var commands: CommandClient {
        var client = CommandClient(secrets: secrets)
        if let server = test?.server { client.baseURL = server }
        return client
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(iconClicked)
        status = item

        watcher.onAction = { [weak self] in self?.handle($0) }
        choices.$shortcut.sink { [weak self] in self?.watcher.shortcut = $0 }.store(in: &following)
        clipboard.onChange = { [weak self] in if self?.card.model.isOpen == true { self?.showClips() } }
        choices.$keepsClipboard.sink { [weak self] in self?.keepClipboard($0) }.store(in: &following)
        note.model.$state.sink { [weak self] state in
            guard state == .starting || state == .listening else { self?.pointer.hide(); return }
            if self?.pointer.isShown == false { self?.isUnseen = false } // it may be over since the last time
            self?.pointer.show()
            self?.pointer.hears = state == .listening
        }.store(in: &following)
        recorder.onLevel = { [weak self] in self?.pointer.swell($0) }
        recorder.testAudio = test?.audio
        setup.onChange = { [weak self] in self?.permissionsChanged() }
        try? history.prune(now: Date())
        history.keepInterrupted()
        connect(card.model)
        card.onOpen = { [weak self] in self?.setup.refresh(); self?.showHistory(); self?.clipboard.look(); self?.showClips(); self?.showNames(); self?.card.model.paused = IsSecureEventInputEnabled() }
        card.onClose = { [weak self] in self?.stopPicking() }
        permissionsChanged()
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.permissionsChanged(); self?.restartUnseen() }
        }
        if let test { test.run(self); return }
        if !setup.isReady { openCard(); return }
        let login = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !login { note.show(.message(MacText.Card.title(key: choices.shortcut.name), good: true), for: 5) }
    }

    func applicationWillTerminate(_ notification: Notification) { pointer.hide(); recorder.close() }

    /// Not while something is said or written, and not again and again when it doesn't help.
    nonisolated static func mayRestart(isBusy: Bool, last: Date?, now: Date = Date()) -> Bool {
        !isBusy && last.map { now.timeIntervalSince($0) > 3600 } ?? true
    }

    /// It never listens unseen for long: it starts itself again, which is over in a second.
    private func restartUnseen() {
        guard isUnseen, test == nil else { return }
        let isBusy = watcher.machine.isListening || recording != nil || jobs > 0 || card.hasKeyboard
        guard Self.mayRestart(isBusy: isBusy, last: UserDefaults.standard.object(forKey: "restartedUnseen") as? Date) else { return }
        // The shell waits until this one has quit, as there can't be two of it
        let again = Process()
        again.executableURL = URL(fileURLWithPath: "/bin/sh")
        again.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec open -g \"$2\"", "sh", String(getpid()), Bundle.main.bundlePath]
        guard (try? again.run()) != nil else { return }
        UserDefaults.standard.set(Date(), forKey: "restartedUnseen")
        NSApp.terminate(nil)
    }

    /// Opening the app again, from anywhere, opens the card.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { NSApp.hide(nil); openCard(); return false }

    /// While it listens, a click ends the talking, like the key. macOS hides the key from us while a password box has the
    /// cursor, so there it is the only way.
    @objc func iconClicked() {
        if watcher.machine.isListening { watcher.timeUp(); return }
        // The same click may just have closed it, as a click outside the card
        if card.model.isOpen { card.close() } else if Date().timeIntervalSince(card.closedAt) > 0.4 { openCard() }
    }

    func openCard() {
        guard !watcher.machine.isListening else { return }
        card.open(under: status?.button?.window?.frame)
    }

    // MARK: Clipboard

    private func keepClipboard(_ on: Bool) {
        if on { clipboard.start() } else { clipboard.stop() }
        watcher.onClipboard = on ? { [weak self] in self?.clipboardKey() } : nil
        showClips()
    }

    /// ⌃⌘V: opens the clipboard, and closes it again.
    private func clipboardKey() {
        if card.model.isOpen {
            if card.model.showsClips { card.close() } else { card.model.resetCard(); card.model.showsClips = true }
        } else if !watcher.machine.isListening { card.open(under: status?.button?.window?.frame, clips: true) }
    }

    private func showClips() {
        let list = clips.list(), allowed = clipboard.isAllowed
        if list != card.model.clips { card.model.clips = list }
        if allowed != card.model.clipsAllowed { card.model.clipsAllowed = allowed }
    }

    private func change(_ change: (inout ClipList) -> Void) { try? clips.change(change); showClips() }

    /// Into the box with the cursor, exactly as it was copied. The card gives the keyboard back first, when an edit took it.
    private func typeClip(_ text: String) {
        let hadKeyboard = card.hasKeyboard
        card.close()
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        Task {
            if hadKeyboard { try? await Task.sleep(for: .milliseconds(150)) }
            let place = if let app { await ScreenReader.place(in: app) } else { Place?.none }
            let ending = await deliver(text, to: place, spaced: false)
            settle(ending.message, seconds: ending.seconds)
        }
    }

    private func permissionsChanged() {
        watcher.start()
        showWhetherItWorks()
        setIcon()
        if card.model.isOpen {
            showHistory()
            showClips()
            let paused = IsSecureEventInputEnabled()
            if card.model.paused != paused { card.model.paused = paused }
        }
        if setup.isReady, !wasReady { wasReady = true; card.close(); note.show(.message(MacText.Note.ready(key: choices.shortcut.name), good: true), for: 5) }
    }

    private func showWhetherItWorks() {
        let unusable = !watcher.canUse(choices.shortcut)
        if card.model.unusable != unusable { card.model.unusable = unusable }
    }

    /// What the buttons in the card do.
    private func connect(_ model: CardModel) {
        model.pick = { [weak self] in self?.card.model.picking == true ? self?.stopPicking() : self?.startPicking() }
        model.copy = { [weak self] in self?.typer.leaveOnClipboard($0) }
        model.delete = { [weak self] id in try? self?.history.delete(id: id); self?.showHistory() }
        model.clear = { [weak self] in self?.clearHistory() }
        model.retry = { [weak self] id in self?.card.close(); self?.note.show(.writing); self?.write(id, for: nil) } // onto the clipboard
        model.turnOff = { NSApp.terminate(nil) }
        model.typeClip = { [weak self] in self?.typeClip($0) }
        model.saveClip = { [weak self] id, text in self?.change { $0.edit(id, to: text) } }
        model.favourClip = { [weak self] id, on in self?.change { $0.setFavourite(id, on, now: Date()) } }
        model.deleteClip = { [weak self] id in self?.change { $0.delete(id) } }
        model.clearClips = { [weak self] in try? self?.clips.clear(); self?.showClips() }
        model.addNames = { [weak self] typed in
            guard let self else { return typed }
            defer { showNames() }
            return (try? names.add(typed)) ?? typed
        }
        model.deleteName = { [weak self] in try? self?.names.delete($0); self?.showNames() }
        model.allowClips = { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!) }
    }

    /// Deleted at once; the card shows them leaving.
    private func clearHistory() {
        try? history.clear()
        card.model.replaced = nil
        card.model.leaving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.showHistory(); self?.card.model.leaving = false }
    }

    // MARK: Another shortcut

    /// The next key that is pressed becomes the shortcut. No app gets it. After 10 seconds the old one stays.
    func startPicking() {
        guard watcher.access != .none, !watcher.machine.isListening else { return }
        card.model.pickNote = nil
        card.model.picking = true
        limitPicking()
        watcher.onPick = { [weak self] pick in
            guard let self, self.card.model.picking else { return }
            switch pick {
            case .yes(let shortcut): self.choices.shortcut = shortcut; self.stopPicking()
            case .no(let why): self.card.model.pickNote = why; self.limitPicking()
            case .cancel: self.stopPicking()
            }
        }
        guard watcher.access == .someApps else { return }
        // Shown no keys of other apps, it takes the one that is pressed in the card
        card.model.takeKeyboard()
        pickKeys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let watcher = self?.watcher, let key = event.cgEvent, watcher.handle(key.type, key) else { return event }
            return nil
        }
    }

    private func limitPicking() {
        pickLimit?.invalidate()
        pickLimit = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.stopPicking() } }
    }

    private func stopPicking() {
        pickLimit?.invalidate()
        watcher.onPick = nil
        if let pickKeys { NSEvent.removeMonitor(pickKeys) }
        pickKeys = nil
        showWhetherItWorks()
        if card.model.picking { card.model.picking = false }
    }

    private func showHistory() {
        let entries = history.all().compactMap(Entry.init)
        if entries != card.model.entries { card.model.entries = entries }
    }

    /// As they are in the file, which can be edited by hand.
    private func showNames() { card.model.names = names.names }

    // MARK: Talking

    private func handle(_ action: PressMachine.Action) {
        switch action {
        case .none: break
        case .start: begin()
        case .keepListening: note.model.locked = true; stopLive() // a tap: the words come at the end
        case .finish: finish()
        case .drop: throwAway()
        }
    }

    private func begin() {
        guard test != nil || setup.savedKey != nil, test != nil || AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            watcher.abort()
            openCard()
            return
        }
        guard let record = try? history.begin(mimeType: Recorder.mimeType, rawMode: false) else {
            watcher.abort()
            settle(.message(MacText.Note.cannotSave, good: false))
            return
        }
        recording = record
        wasCut = false
        talk += 1
        let mine = talk
        card.close()
        note.model.locked = false
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let start = Task { () -> Place? in if let app { await ScreenReader.place(in: app) } else { nil } }
        self.start = start
        note.show(.starting)
        limit = Timer.scheduledTimer(withTimeInterval: Self.longest, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.watcher.timeUp() }
        }
        let ended: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, self.talk == mine, self.watcher.machine.isListening else { return }
            self.wasCut = true
            self.watcher.timeUp()
        }
        recorder.start(into: history.audioURL(for: record.id), ended: ended) { [weak self] ok in
            guard let self, self.talk == mine, self.watcher.machine.isListening else { return }
            guard ok else {
                self.recording = nil
                try? self.history.delete(id: record.id)
                self.stopLive()
                self.watcher.abort()
                self.limit?.invalidate()
                self.note.show(.message(MacText.Note.noMicrophone, good: false), for: 4)
                self.setIcon()
                return
            }
            self.note.show(.listening)
            self.play("Tink")
        }
        startLive(mine, start)
        setIcon()
    }

    /// While the shortcut is held, the words are typed as they are said. After a tap nothing is sent until it is over.
    private func startLive(_ mine: Int, _ start: Task<Place?, Never>) {
        let words = LiveWords(secrets: secrets, words: names.names,
                              server: test?.server ?? URL(string: "https://api.openai.com/v1")!, testAudio: test?.audio)
        live = LiveTyping(words: words, typer: typer, start: start, show: { [weak self] in self?.note.hear($0) }, isFree: { [weak self] in self?.jobs == 0 })
        DispatchQueue.main.asyncAfter(deadline: .now() + PressMachine.holdTime + 0.05) { [weak self] in
            guard let self, self.talk == mine, self.watcher.machine.isListening, !self.note.model.locked else { return }
            self.live?.hold()
        }
    }

    private func stopLive() { live?.stop(); live = nil }

    private func finish() {
        limit?.invalidate()
        let held = live?.isHeld == true ? live : nil
        if let held { held.release() } else { stopLive() }
        live = nil
        setIcon()
        let target = whereItGoes()
        note.show(.writing)
        let recording = recording, wasCut = wasCut
        self.recording = nil
        recorder.stop { [weak self] clip in
            guard let self, var record = recording else { return }
            guard let clip, clip.seconds >= 0.3 else {
                try? self.history.delete(id: record.id)
                held?.stop()
                self.settle(wasCut ? .message(MacText.Note.noMicrophone, good: false) : nil)
                return
            }
            if !MochiPointer.drops { self.play("Pop") } // else it is heard when it lands
            guard clip.peak > -55 else { try? self.history.delete(id: record.id); held?.stop(); self.settle(.message(MacText.Note.silent, good: false)); return }
            do {
                record.duration = clip.seconds
                record.status = .pending
                try self.history.update(record)
                if let held { self.end(held, record, for: target, wasCut) } else { self.write(record.id, for: target, wasCut) }
            } catch { held?.stop(); self.settle(.message(MacText.Note.cannotSave, good: false)) }
        }
    }

    /// The box it started in. When it started outside any box, the one that has the cursor when the talking stops, in the same app.
    private func whereItGoes() -> Task<Place?, Never> {
        let start = start, app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return Task {
            guard let place = await start?.value, !place.isBox, app == place.app else { return await start?.value }
            return await ScreenReader.place(in: place.app, patient: false)
        }
    }

    private func throwAway() {
        limit?.invalidate()
        let typed = live?.hasTyped == true
        stopLive()
        setIcon()
        let dropped = recording?.id
        recording = nil
        recorder.stop { [history] _ in if let dropped { try? history.delete(id: dropped) } }
        settle(.message(typed ? MacText.Note.stopped : MacText.Note.dropped, good: true), seconds: 1)
    }

    private func play(_ sound: String) { if test == nil { NSSound(named: sound)?.play() } }

    // MARK: Writing

    /// What the pointer says once a dictation is over.
    private struct Ending {
        var message: TalkModel.State?
        var seconds: Double = 4
        /// The words are at the cursor, and nothing is left for the user to do.
        @MainActor var isTyped: Bool { message == nil || message == AppController.alsoCopied.message }
    }

    /// One after the other, so two quick dictations land in the order they were said.
    /// `wasCut`: once the words are typed, a note says to check the end.
    private func inTurn(wasCut: Bool = false, _ work: @escaping @MainActor () async -> Ending) {
        jobs += 1
        let before = lastJob
        lastJob = Task {
            await before?.value // which may have changed a setting
            var end = await work()
            if wasCut, end.isTyped { end = Ending(message: .message(MacText.Note.microphoneStopped, good: false), seconds: 6) }
            jobs -= 1
            settle(end.message, seconds: end.seconds)
            if card.model.isOpen { showHistory() }
        }
    }

    /// After holding: the words are typed already, but for the last ones. They stay as they were said.
    private func end(_ held: LiveTyping, _ record: DictationRecord, for target: Task<Place?, Never>, _ wasCut: Bool) {
        inTurn(wasCut: wasCut) { [self] in
            @MainActor func keep(_ text: String) {
                var record = record
                record.raw = text
                record.status = text.isEmpty ? .empty : .done
                try? history.update(record)
                try? choices.savesHistory ? history.deleteAudio(for: record.id) : history.delete(id: record.id)
            }
            switch await held.end() {
            case .typed("", _), .deliver(""): keep(""); return Ending(message: .message(MacText.Note.nothingHeard, good: false))
            case .typed(let text, let kept): keep(text); return kept ? Self.alsoCopied : Ending()
            case .deliver(let text): defer { keep(text) }; return await deliver(text, to: target.value)
            case .copy(let text): defer { keep(text) }; return copy(text)
            // From the recording, as after a tap. When a part is typed already, all of it goes on the clipboard
            case .order, .lost(midway: false): return await run(record.id, for: target.value)
            case .orderAfter(let heard, let isTyped): return await run(record.id, for: target.value, heard: heard, isTyped: isTyped)
            case .lost(midway: true): return await run(record.id, for: nil)
            }
        }
    }

    private func write(_ id: UUID, for target: Task<Place?, Never>?, _ wasCut: Bool = false) {
        inTurn(wasCut: wasCut) { [self] in await run(id, for: target?.value) }
    }

    /// "Mic drop" was all that was said, and when. What is said next, this soon, is the order.
    private var calledAt: Date?
    private static let callLasts: TimeInterval = 15

    /// `heard`, `isTyped`: see `MacPipeline.process`.
    private func run(_ id: UUID, for place: Place?, heard: String? = nil, isTyped: Bool = false) async -> Ending {
        let reader = ScreenReader(typer: typer)
        var isSelected = false // by us
        let pipeline = MacPipeline(client: client, history: history, commands: commands,
                                   words: names.names, choices: choices.now, material: { [weak self] in
            guard let place else { return Material() }
            let found = await reader.read(place)
            if let self, !self.watcher.machine.isListening { self.note.show(.working(found.kind)) }
            return found
        }, harder: {
            guard let place, let found = await reader.readByKeys(place) else { return nil }
            isSelected = true
            return found
        })
        let called = calledAt
        let isCalled = called.flatMap { called in history.all().first { $0.id == id }.map { $0.createdAt.timeIntervalSince(called) < Self.callLasts } } ?? false
        calledAt = nil
        let outcome = await pipeline.process(id, heard: heard, isTyped: isTyped, isCalled: isCalled)
        if case .nothing = outcome { calledAt = called } // a cough: the order still comes
        if isSelected, let place, isOpen(place) {
            if case .did(let result, _, _) = outcome, [.replace, .add, .clear].contains(result.place) {} else { Typer.pressRight() }
        }
        // Only when the words are where they belong. One that failed stays until it could be typed, or its words would be lost
        defer { if !choices.savesHistory { if case .failed = outcome {} else { try? history.delete(id: id) } } }
        switch outcome {
        case .type(let text): return await deliver(text, to: place)
        case .did(let result, let about, let before): return await deliver(result, about: about, saidBefore: before, to: place)
        case .called:
            calledAt = Date()
            return Ending(message: .message(MacText.Order.empty, good: false), seconds: 6)
        case .nothing: return Ending(message: .message(MacText.Note.nothingHeard, good: false))
        case .failed(let error): return Ending(message: .message(error.macText, good: false), seconds: 6)
        }
    }

    private static let alsoCopied = Ending(message: .message(MacText.Note.doneAndCopied, good: true), seconds: 3)

    private func copy(_ text: String, _ message: String = MacText.Note.copied) -> Ending {
        typer.leaveOnClipboard(text)
        return Ending(message: .message(message, good: true), seconds: 6)
    }

    /// Asked last, right before the text is pasted: not into our own card either.
    private func isOpen(_ place: Place) -> Bool { Place.isOpen(place.app) && !card.hasKeyboard }

    /// Never into another box than the one it was said for, and never into a password box.
    private func deliver(_ text: String, to place: Place?, spaced: Bool = true) async -> Ending {
        guard let place, place.app != ProcessInfo.processInfo.processIdentifier || test != nil else { return copy(text) }
        let (found, needsSpace) = await ScreenReader.landing(for: place), landing = found.when(allowed: Access.isAllowed(in: place.app))
        guard landing != .notAllowed else { return copy(text, MacText.Note.appNotAllowed) }
        guard landing != .copy, isOpen(place) else { return copy(text) }
        let text = spaced && needsSpace ? " " + text : text
        guard landing == .type else { typer.typeAndKeep(text); return Self.alsoCopied }
        typer.type(text)
        return Ending()
    }

    /// An order: over the text it was about, or on the clipboard when that was asked or nothing else is safe. `saidBefore`: the words
    /// before it. They are part of what an order wrote, and are typed as a dictation when it wrote nothing.
    private func deliver(_ result: CommandResult, about: Material, saidBefore: String, to place: Place?) async -> Ending {
        if !saidBefore.isEmpty, ![.replace, .add, .clear].contains(result.place) {
            _ = await deliver(saidBefore, to: place)
            if result.place == .clipboard { try? await Task.sleep(for: .seconds(Typer.pasteTime)) } // the app still reads it from there
        }
        switch result.place {
        case .settings:
            choices.now = result.change.applied(to: choices.now)
            return Ending(message: .message(result.change.message, good: true))
        case .cannot, .dictation: return Ending(message: .message(result.text, good: false), seconds: 6)
        case .noText: return Ending(message: .message(about.editable == .yes ? MacText.Order.noText : MacText.Order.selectFirst, good: false), seconds: 6)
        case .clipboard: return copy(result.text)
        case .clear where about.kind == .nothing: return saidBefore.isEmpty ? Ending(message: .message(MacText.Order.noText, good: false)) : Ending()
        case .replace, .add, .clear: break
        }
        let old = about.with(saidBefore)
        let new = result.place == .add && !old.isBlank ? old.trimmingCharacters(in: .newlines) + "\n\n" + result.text : result.text
        guard let place, about.editable != .no || about.kind == .nothing else { return copy(new) }
        if about.kind == .nothing { return await deliver(new, to: place) } // like dictation, at the cursor
        let landing = await ScreenReader.landing(for: place).0.when(allowed: Access.isAllowed(in: place.app))
        guard landing != .notAllowed else { return copy(new, MacText.Note.appNotAllowed) }
        guard landing != .copy, isOpen(place) else { return copy(new) }
        let reader = ScreenReader(typer: typer)
        switch about.kind {
        case .nothing: break
        case .selection:
            guard await reader.stillSelected(place, about.text) else { return copy(new, MacText.Note.changed) }
        case .box:
            guard await reader.selectBox(place, holding: about.text) else { return copy(new, MacText.Note.changed) }
        }
        guard isOpen(place) else { return copy(new) }
        card.model.replaced = about.text
        let done = Ending(message: .message(MacText.Note.done, good: true), seconds: 3)
        if result.place == .clear { Typer.pressDelete(); return done }
        if about.editable != .yes { typer.typeAndKeep(about.dressed(new)); return Self.alsoCopied }
        typer.type(about.dressed(new))
        return done
    }

    /// Unless the next one is already running.
    private func settle(_ message: TalkModel.State?, seconds: Double = 4) {
        guard !watcher.machine.isListening else { return }
        if let message { note.show(message, for: seconds) } else { note.show(jobs > 0 ? .writing : .hidden) }
    }

    // MARK: Icon and menu

    static func icon(works: Bool, listens: Bool) -> (LineIcon, isChosen: Bool) { works ? (.mic, listens) : (.triangleAlert, false) }

    private func setIcon() {
        let listening = watcher.machine.isListening
        let now = Self.icon(works: watcher.isRunning && (setup.savedKey != nil || test != nil), listens: listening)
        if let icon, icon == now { return }
        icon = now
        let image = now.0.image(isChosen: now.isChosen)
        image?.accessibilityDescription = Strings.App.name
        status?.button?.image = image
    }

    /// ⌘Q and ⌘W only close the card: the shortcut keeps working. Turning it off is in the card itself.
    @objc private func closeCard() {
        card.close()
        if watcher.isRunning, !watcher.machine.isListening { note.show(.message(MacText.Note.closed(key: choices.shortcut.name), good: true), for: 3) }
    }

    /// Without an Edit menu, ⌘V doesn't work in the key box.
    private func mainMenu() -> NSMenu {
        let edit = NSMenu(title: MacText.Menu.edit)
        edit.addItem(withTitle: MacText.Menu.cut, action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: MacText.Menu.copy, action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: MacText.Menu.paste, action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: MacText.Menu.selectAll, action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let app = NSMenu()
        for key in ["q", "w"] {
            app.addItem(withTitle: MacText.Menu.close, action: #selector(closeCard), keyEquivalent: key).target = self
        }
        let main = NSMenu()
        for menu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }
}
