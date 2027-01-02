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
    /// Where the cursor was when the talking started, and in which app.
    private var start: Task<Place?, Never>?
    /// macOS shows none of our windows, not even new ones. Only another start helps then.
    private(set) var isUnseen = false
    private var startApp: pid_t?
    /// Return ended the talking, and waits until the words are written.
    private var sending: Return?
    /// Listening by itself, when that is turned on: which box has the cursor, and what is said there.
    let boxes = BoxWatcher()
    let ear: BoxListener
    /// Waits for a whistle there, when that is turned on.
    let whistler: Whistler
    private let earRecorder: Recorder
    /// What was written along last, and may still be gone on with.
    private var boxText: BoxText?
    private var notLanded = 0      // goes up when words didn't get to where they belong
    private var wasTalking = false
    /// Turned off with the shortcut: that is a mic drop, also when nobody said anything.
    private var drops = false
    private var call = (at: 0.0, times: 0)
    /// Without a microphone it tries again now and then, and says so once.
    private var trouble = (until: 0.0, isTold: false)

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
        earRecorder = test?.ear ?? Recorder()
        let speech = SpeechEar(source: test?.sound ?? LiveEar())
        whistler = Whistler(ear: speech)
        ear = BoxListener(recorder: earRecorder, ear: speech, history: history, folder: Self.keptHere(folder.appendingPathComponent("Listening", isDirectory: true)))
        super.init()
        pointer.lands = { [weak self] again in if self?.test == nil { Thud.play(again: again) } }
        pointer.onRenew = { [weak self] in self?.note.renew(); self?.card.renew() }
        card.onRenew = { [weak self] in self?.note.renew(); self?.pointer.renew() }
        pointer.onUnseen = { [weak self] in self?.isUnseen = true; self?.watcher.timeUp(); self?.ear.stop() } // nobody would know that it still listens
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
        // Listening by itself, it goes on after a message is sent
        choices.$listensInBoxes.sink { [weak self] in self?.watcher.onReturn = $0 ? nil : { self?.returnComes() ?? false } }.store(in: &following)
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
        earRecorder.onLevel = { [weak self] in self?.pointer.swell($0) }
        note.beside = { [weak self] in self?.pointer.beside ?? 0 }
        ear.onChange = { [weak self] in self?.earChanged($0) }
        ear.onSaid = { [weak self] in self?.write($0, wasCut: $1); self?.settle(nil) }
        ear.alongside = { [weak self] in self?.writer(for: $0) }
        ear.onTrouble = { [weak self] in self?.earFailed($0) }
        ear.isInCall = { [weak self] in self?.isInCall ?? false }
        boxes.onLook = { [weak self] in self?.keepUp() }
        boxes.onTyping = { [weak self] in self?.ear.rest() }
        whistler.onWhistle = { [weak self] in self?.whistled() }
        choices.$listensInBoxes.combineLatest(choices.$whistleSends).sink { [weak self] in self?.listenByItself(words: $0, whistles: $1) }.store(in: &following)
        setup.onChange = { [weak self] in self?.permissionsChanged() }
        try? history.prune(now: Date())
        history.keepInterrupted()
        connect(card.model)
        card.onOpen = { [weak self] in self?.ear.stop(); self?.whistle(false); self?.setup.refresh(); self?.showHistory(); self?.clipboard.look(); self?.showClips(); self?.showNames(); self?.card.model.paused = IsSecureEventInputEnabled() }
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

    func applicationWillTerminate(_ notification: Notification) { pointer.hide(); recorder.close(); ear.close() }

    /// Not while something is said or written, and not again and again when it doesn't help.
    nonisolated static func mayRestart(isBusy: Bool, last: Date?, now: Date = Date()) -> Bool {
        !isBusy && last.map { now.timeIntervalSince($0) > 3600 } ?? true
    }

    /// Somebody talks or writes, or something is still being written.
    var isBusy: Bool { watcher.machine.isListening || recording != nil || ear.isOn || jobs > 0 || card.hasKeyboard }

    /// It never listens unseen for long: it starts itself again, which is over in a second.
    private func restartUnseen() {
        guard isUnseen, test == nil else { return }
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
        case .start: if ear.isOn { watcher.abort(); turnOff() } else if callBack() { watcher.abort() } else { begin() }
        case .keepListening: note.model.locked = true; writeAlong() // a tap
        case .finish: finish()
        case .drop: throwAway()
        }
    }

    private func begin() {
        ear.stop() // it is off already, unless it came on since the key went down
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
        startApp = app
        sending = nil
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
                self.leaveAlong()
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

    /// While the shortcut is held, the words are typed as they are said. After a tap nothing is sent until it is over, unless
    /// "Type while I talk" is on (`writeAlong`).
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

    /// After a tap: who writes along, and where the sound for that comes from.
    private var tapped: (writer: BoxWriter, sound: LiveTyping)?
    /// Taps that are written along and not put right yet. Until then `boxes` says when a finger moves the cursor.
    private var alongs = 0

    /// A tap: the words come at the end, or while they are said when that is turned on.
    private func writeAlong() {
        guard let live, let start, let writer = writer(for: start, afterTap: true) else { stopLive(); return }
        self.live = nil
        tapped = (writer, live)
        alongs += 1
        boxes.start()
        live.pass(to: writer.sink)
    }

    private func isPutRight() {
        alongs -= 1
        if alongs == 0, !choices.listensInBoxes, !choices.whistleSends { boxes.stop() }
    }

    /// Nothing more comes of it. What was written along stays, or goes away again.
    private func leaveAlong(dropping: Bool = false) {
        guard let (writer, sound) = tapped else { return }
        tapped = nil
        sound.stop()
        if dropping { Task { await writer.drop().value; isPutRight() } } else { writer.leave(); isPutRight() }
    }

    private func finish() {
        limit?.invalidate()
        let held = live?.isHeld == true ? live : nil
        if let held { held.release() } else { stopLive() }
        live = nil
        let along = tapped?.writer, sending = sending
        self.sending = nil
        if let (writer, sound) = tapped { writer.release(sending: sending != nil) { await sound.hush() } }
        tapped = nil
        // What was typed already stays
        let leave = { [weak self] in held?.stop(); if let along { along.leave(); self?.isPutRight() } }
        setIcon()
        let target = whereItGoes()
        note.show(.writing)
        let recording = recording, wasCut = wasCut
        self.recording = nil
        recorder.stop { [weak self] clip in
            guard let self, var record = recording else { return }
            guard let clip, clip.seconds >= 0.3 else {
                try? self.history.delete(id: record.id)
                leave()
                if let sending, !wasCut { self.inTurn(sending: sending) { Ending(isIn: true) } } else { self.settle(wasCut ? .message(MacText.Note.noMicrophone, good: false) : nil) }
                return
            }
            if !MochiPointer.drops { self.play("Pop") } // else it is heard when it lands
            guard clip.peak > -55 else { try? self.history.delete(id: record.id); leave(); self.settle(.message(MacText.Note.silent, good: false)); return }
            do {
                record.duration = clip.seconds
                record.status = .pending
                try self.history.update(record)
                if let held { self.end(held, record, for: target, wasCut, sending) } else if let along { self.end(along, record, for: target, wasCut, sending) } else { self.write(record.id, for: target, wasCut, sending) }
            } catch { leave(); self.settle(.message(MacText.Note.cannotSave, good: false)) }
        }
    }

    /// Return, pressed while it listened: in which box, and when.
    private struct Return { let place: Task<Place, Never>, at: TimeInterval }

    /// True when it waits until the words are in the box, as it would send the message without them. In another app than the one they are
    /// for, it has nothing to wait for.
    private func returnComes() -> Bool {
        guard recording != nil, let app = startApp, app == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        sending = Return(place: Task { await ScreenReader.glance(at: app, wakes: false) }, at: ProcessInfo.processInfo.systemUptime)
        return true
    }

    /// Now it can be pressed, unless it would do something else by now. `isWritten`: the label of a box can change with its first words.
    private func press(_ sending: Return, isWritten: Bool) async {
        let place = await sending.place.value, now = await ScreenReader.glance(at: place.app, wakes: false)
        if let old = place.focus, let new = now.focus { guard CFEqual(old, new), isWritten || place.label == now.label else { return } }
        guard isOpen(place), watcher.typedAt <= sending.at else { return }
        watcher.pressReturn()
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
        leaveAlong(dropping: true)
        setIcon()
        let dropped = recording?.id
        recording = nil
        recorder.stop { [history] _ in if let dropped { try? history.delete(id: dropped) } }
        settle(.message(typed ? MacText.Note.stopped : MacText.Note.dropped, good: true), seconds: 1)
    }

    private func play(_ sound: String) { if test == nil { NSSound(named: sound)?.play() } }

    // MARK: Listening by itself

    private func listenByItself(words: Bool, whistles: Bool) {
        if !words { ear.stop() }
        if !whistles { whistler.turn(on: false); setIcon() }
        trouble = (0, false)
        guard words || whistles else { if alongs == 0 { boxes.stop() }; return }
        SpeechEar.wake()
        boxes.start()
    }

    /// Nobody touched the Mac or said anything for this long: the microphone goes off, until somebody touches it.
    static let patience: TimeInterval = 300

    /// What should listen now, and what does. Looked at with every answer of the app in front, three times a second, so
    /// nothing that is in the way for a moment keeps it off, and it can't stay on where it shouldn't be.
    private func keepUp() {
        let now = ProcessInfo.processInfo.systemUptime
        let isLeft = recording == nil && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > Self.patience && now - ear.heardAt > Self.patience
        // Not in our own card, not in a password box, and nowhere once it was dropped or while Mochi can't be shown
        let box = card.model.isOpen || IsSecureEventInputEnabled() || isLeft || choices.isDropped || isUnseen ? nil : boxes.box
        // While the shortcut is in use, that one listens: for as long as you like
        let words = choices.listensInBoxes && (setup.isReady || test != nil) && recording == nil && now > trouble.until
        let whistles = choices.whistleSends && (test != nil || AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        guard let box, words || whistles else { ear.stop(); whistle(false); return }
        guard !isCalled(now) else { ear.stop(dropping: true); whistle(false); return } // that was for somebody else
        if !words { ear.stop() } else if ear.isOn { ear.move(to: box) } else { ear.listen(in: box) }
        whistle(whistles)
    }

    private func whistle(_ on: Bool) {
        guard on != whistler.isOn else { return }
        whistler.turn(on: on)
        setIcon()
    }

    /// In a call it doesn't begin. Once it listens, a single sound of an app that also listens is no call yet.
    private func isCalled(_ now: TimeInterval) -> Bool {
        guard test == nil else { return false }
        let isOn = ear.isOn || whistler.isOn
        guard now - call.at > 0.9 || !isOn && call.times == 0 else { return !isOn } // it takes a moment to ask
        call = (now, Call.isOn ? call.times + 1 : 0)
        return isOn ? isInCall : call.times > 0
    }

    private var isInCall: Bool { call.times > 1 }

    /// The shortcut, once it was dropped: it listens by itself again, here and in every box after this one. False where it can't,
    /// as without a box or in a call. There the shortcut is for talking as always, and it stays dropped.
    private func callBack() -> Bool {
        guard choices.isDropped, choices.listensInBoxes else { return false }
        choices.isDropped = false
        trouble = (0, false)
        keepUp()
        if !ear.isOn { choices.isDropped = true; whistle(false) }
        return ear.isOn
    }

    /// The shortcut, while it listens by itself. What was said until then is written.
    private func turnOff(dropping: Bool = false) {
        choices.isDropped = true
        drops = !dropping
        ear.stop(dropping: dropping)
        whistle(false)
    }

    private func earFailed(_ why: String) {
        let isNew = !trouble.isTold
        trouble = (ProcessInfo.processInfo.systemUptime + 30, true)
        if isNew { settle(.message(why, good: false)) }
    }

    /// Who writes along while somebody talks to this box. The words of an order are for MicDrop, so those wait for the end.
    /// `afterTap`: it is a text of its own, and goes on after a pause.
    private func writer(for place: Task<Place?, Never>, afterTap: Bool = false) -> BoxWriter? {
        guard choices.typesAlong else { return nil }
        let names = names.names, client = client
        let pipeline = MacPipeline(client: client, history: history, commands: commands, words: names, choices: choices.now, material: { Material() })
        let tidy: BoxWriter.Tidy? = afterTap && choices.fixesAtPause ? { await pipeline.tryToClean($0, written: $1) } : nil
        let line = OpenAILiveLine(secrets: secrets, names: names, server: test?.server ?? URL(string: "https://api.openai.com/v1")!)
        return BoxWriter(line: line, place: place, hands: RealHands(typer: typer), english: choices.now.english, before: { [weak self] in afterTap ? nil : self?.boxText }, isFree: { [weak self] in self?.jobs == 0 }, touchedAt: { [weak self] in self?.boxes.touchedAt ?? 0 },
                         shows: { [weak self] in if afterTap { self?.note.hear($0) } }, tidy: tidy) {
            try? await client.cleanup(transcript: $0, systemPrompt: MacPrompt.phrase(words: names, after: $1, written: $2))
        }
    }

    /// What was said to a box without a key.
    private func write(_ said: BoxListener.Said, wasCut: Bool) {
        guard let writer = said.writer else { write(said.record.id, for: said.place, wasCut, byItself: true); return }
        inTurn(wasCut: wasCut) { [self] in
            let end = await end(writer, said.record, for: said.place)
            return end.message == .message(MacText.Note.nothingHeard, good: false) ? Ending() : end
        }
    }

    /// After a tap: most of it is written already.
    private func end(_ writer: BoxWriter, _ record: DictationRecord, for target: Task<Place?, Never>, _ wasCut: Bool, _ sending: Return?) {
        inTurn(wasCut: wasCut, sending: sending) { [self] in
            defer { boxText = nil; isPutRight() } // what is said next is another text
            boxText = nil
            return await end(writer, record, for: target, isQuick: sending != nil)
        }
    }

    /// `isQuick`: Return waits for it, so the recording isn't sent when what is missing was heard already.
    private func end(_ writer: BoxWriter, _ record: DictationRecord, for place: Task<Place?, Never>, isQuick: Bool = false) async -> Ending {
        let tidies = choices.fixesAtPause
        // Only the last words are missing
        if isQuick || !tidies, await writer.writeRest(tidying: tidies) {
            var record = record
            record.raw = await writer.everything()
            if tidies { record.cleaned = writer.written }
            record.status = (record.cleaned ?? record.raw)?.isBlank ?? true ? .empty : .done
            try? history.update(record)
            try? choices.savesHistory && record.status == .done ? history.deleteAudio(for: record.id) : history.delete(id: record.id)
            return record.status == .done ? Ending(isIn: isQuick) : Ending(message: .message(MacText.Note.nothingHeard, good: false))
        }
        return await run(record.id, for: place.value, along: writer)
    }

    /// Presses Return in the box with the cursor. What was said just before is typed first; when that fails, nothing is sent.
    /// After a tap it ends the talking too, like the key.
    private func whistled() {
        guard let box = boxes.box, !watcher.enter(), recording == nil else { return }
        let before = notLanded
        // As the box is now: in many chats its label changes with the first message
        let place = Task { await ScreenReader.glance(at: box.app, wakes: false) }
        ear.finish { [self] in
            let waits = jobs > 0
            inTurn { [self] in
                var place = await place.value
                if waits { try? await Task.sleep(for: .milliseconds(250)) } // the app still puts the words in
                // What was written there meanwhile may have changed its label too
                if waits, notLanded == before, let text = boxText, let now = await ScreenReader.holds(text.written, in: text.place) { place = now }
                guard notLanded == before, CursorTrack.counts(place), await ScreenReader.landing(for: place).0 == .type, isOpen(place) else { return Ending() }
                Typer.pressReturn()
                return Ending()
            }
        }
    }

    private func earChanged(_ state: BoxListener.State) {
        watcher.onEsc = state == .talking ? { [weak self] in self?.dropWhatIsSaid() } : nil
        setIcon()
        switch state {
        case .opening: pointer.keepsArrow = true; note.show(.starting)
        case .quiet: trouble.isTold = false; note.show(.listening); settle(nil)
        case .talking: break
        case .off:
            // Only words are worth a mic drop, and turning it off
            if !wasTalking, !drops { pointer.leave() }
            drops = false
            settle(nil)
            pointer.keepsArrow = false
        }
        wasTalking = state == .talking
    }

    /// Esc. Whoever drops it may still be talking, so it is off then, as after the shortcut.
    private func dropWhatIsSaid() {
        turnOff(dropping: true)
        settle(.message(MacText.Note.dropped, good: true), seconds: 1)
    }

    // MARK: Writing

    /// What the pointer says once a dictation is over.
    private struct Ending {
        var message: TalkModel.State?
        var seconds: Double = 4
        /// The app has put them in already. Otherwise it needs a moment before the next key.
        var isIn = false
        /// The words are at the cursor, and nothing is left for the user to do.
        @MainActor var isTyped: Bool { message == nil || message == AppController.alsoCopied.message }
        /// Nobody said anything, so nothing is missing either.
        @MainActor var isNothing: Bool { message == .message(MacText.Note.nothingHeard, good: false) }
        /// Also those that an order wrote over others.
        @MainActor var isLanded: Bool { isTyped || message == .message(MacText.Note.done, good: true) }
    }

    /// One after the other, so two quick dictations land in the order they were said.
    /// `wasCut`: once the words are typed, a note says to check the end. `sending`: then Return is pressed, but never when some of
    /// them are missing.
    private func inTurn(wasCut: Bool = false, sending: Return? = nil, _ work: @escaping @MainActor () async -> Ending) {
        jobs += 1
        let before = lastJob
        lastJob = Task {
            await before?.value // which may have changed a setting
            var end = await work()
            if !end.isLanded { notLanded += 1 }
            if let sending, !wasCut, end.isLanded || end.isNothing {
                if end.isLanded, !end.isIn { try? await Task.sleep(for: .milliseconds(250)) }
                await press(sending, isWritten: !end.isNothing)
            }
            if wasCut, end.isTyped { end = Ending(message: .message(MacText.Note.microphoneStopped, good: false), seconds: 6) }
            jobs -= 1
            settle(end.message, seconds: end.seconds)
            if card.model.isOpen { showHistory() }
        }
    }

    /// After holding: the words are typed already, but for the last ones. They stay as they were said.
    private func end(_ held: LiveTyping, _ record: DictationRecord, for target: Task<Place?, Never>, _ wasCut: Bool, _ sending: Return?) {
        inTurn(wasCut: wasCut, sending: sending) { [self] in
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
            case .lost(midway: true): return await run(record.id, for: nil)
            }
        }
    }

    /// `byItself`: nobody pressed a key, so a cough that has no words is nothing to talk about.
    private func write(_ id: UUID, for target: Task<Place?, Never>?, _ wasCut: Bool = false, _ sending: Return? = nil, byItself: Bool = false) {
        inTurn(wasCut: wasCut, sending: sending) { [self] in
            let end = await run(id, for: target?.value)
            return byItself && end.message == .message(MacText.Note.nothingHeard, good: false) ? Ending() : end
        }
    }

    private func run(_ id: UUID, for place: Place?, along writer: BoxWriter? = nil) async -> Ending {
        let reader = ScreenReader(typer: typer)
        let pipeline = MacPipeline(client: client, history: history, commands: commands,
                                   words: names.names, choices: choices.now) { [weak self] in
            guard let place else { return Material() }
            let found = await reader.read(place)
            if let self, !self.watcher.machine.isListening, !self.ear.isOn { self.note.show(.working(found.kind)) }
            return found
        }
        let outcome = await pipeline.process(id, soFar: writer.map { writer in { @MainActor @Sendable in await writer.soFar() } })
        // Only when the words are where they belong. One that failed stays until it could be typed, or its words would be lost
        defer { if !choices.savesHistory { if case .failed = outcome {} else { try? history.delete(id: id) } } }
        switch outcome {
        case .type(let text):
            guard let writer else { return await deliver(text, to: place) }
            return await put(text, id, writer, pipeline, for: place)
        case .leave:
            boxText = nil
            guard let writer, await !writer.writeRest() else { return Ending() }
            return await copy(LiveWords.shown(writer.everything()))
        case .did(let result, let about): return await deliver(result, about: about, to: place)
        case .nothing: return Ending(message: .message(MacText.Note.nothingHeard, good: false))
        case .failed(let error): return Ending(message: .message(error.macText, good: false), seconds: 6)
        }
    }

    /// In place of what was written along. When that isn't what stands there any more, only what is missing is written.
    private func put(_ text: String, _ id: UUID, _ writer: BoxWriter, _ pipeline: MacPipeline, for place: Place?) async -> Ending {
        let old = boxText
        boxText = nil
        let hasWritten = writer.hasWritten
        if await writer.put(text) {
            let record = history.all().first { $0.id == id }
            boxText = writer.result(record?.raw ?? text, id)
            // The sentence went on, so it is one in History too
            for part in boxText?.records.dropLast() ?? [] { try? history.delete(id: part) }
            boxText?.records = [id]
            return Ending()
        }
        if hasWritten { return await writer.writeRest() ? Ending() : copy(text) }
        // Nothing of it is there. What was said before it is, but was changed since
        guard old != nil, let raw = await Optional(writer.everything()), !raw.isBlank else { return await deliver(text, to: place) }
        return await deliver(pipeline.clean(raw), to: place)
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

    /// An order: over the text it was about, or on the clipboard when that was asked or nothing else is safe.
    private func deliver(_ result: CommandResult, about: Material, to place: Place?) async -> Ending {
        if result.place == .settings {
            choices.now = result.change.applied(to: choices.now)
            return Ending(message: .message(result.change.message, good: true))
        }
        if result.place == .cannot { return Ending(message: .message(result.text, good: false), seconds: 6) }
        guard result.place != .clipboard, let place, about.editable != .no || about.kind == .nothing else { return copy(result.text) }
        if about.kind == .nothing { return await deliver(result.text, to: place) } // like dictation, at the cursor
        let landing = await ScreenReader.landing(for: place).0.when(allowed: Access.isAllowed(in: place.app))
        guard landing != .notAllowed else { return copy(result.text, MacText.Note.appNotAllowed) }
        guard landing != .copy, isOpen(place) else { return copy(result.text) }
        let reader = ScreenReader(typer: typer)
        switch about.kind {
        case .nothing: break
        case .selection:
            guard await reader.stillSelected(place, about.text) else { return copy(result.text, MacText.Note.changed) }
        case .box:
            guard await reader.selectBox(place, holding: about.text) else { return copy(result.text, MacText.Note.changed) }
        }
        guard isOpen(place) else { return copy(result.text) }
        card.model.replaced = about.text
        if about.editable != .yes { typer.typeAndKeep(about.dressed(result.text)); return Self.alsoCopied }
        typer.type(about.dressed(result.text))
        return Ending(message: .message(MacText.Note.done, good: true), seconds: 3)
    }

    /// Unless the next one is already running.
    private func settle(_ message: TalkModel.State?, seconds: Double = 4) {
        guard !watcher.machine.isListening else { return }
        if ear.isOn { // Mochi stays, and it is said next to it
            if case .message(let text, _) = message { note.tell(text, for: seconds) } else { note.tell(jobs > 0 ? MacText.Note.writing + "…" : nil) }
            return
        }
        if let message { note.show(message, for: seconds) } else { note.show(jobs > 0 ? .writing : .hidden) }
    }

    // MARK: Icon and menu

    static func icon(works: Bool, listens: Bool) -> (LineIcon, isChosen: Bool) { works ? (.mic, listens) : (.triangleAlert, false) }

    private func setIcon() {
        let listening = watcher.machine.isListening || ear.isOn || whistler.isOn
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
