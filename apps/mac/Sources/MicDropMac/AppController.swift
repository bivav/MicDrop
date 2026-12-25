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
    let secrets: SecretStore
    let folder: URL
    private let test: TestSetup?
    let choices: ChoiceStore
    private let setup: SetupModel
    /// The words next to the pointer.
    let note = PointerNote()
    let card: Card
    let pointer = MochiPointer()
    private var following: Set<AnyCancellable> = []
    private var status: NSStatusItem?
    private var icon = ""
    private var limit: Timer?
    private var talk = 0          // goes up with every recording, so a late answer of an older one is ignored
    private var jobs = 0
    private var lastJob: Task<Void, Never>?
    private var wasReady: Bool
    private var pickLimit: Timer?
    private var live: LiveTyping?

    init(test: TestSetup?) {
        self.test = test
        folder = test?.folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MicDrop for Mac", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        history = HistoryStore(directory: Self.keptHere(folder.appendingPathComponent("History", isDirectory: true)))
        secrets = test?.fakeKey ?? Self.realKey
        choices = ChoiceStore(defaults: test == nil ? .standard : nil)
        setup = SetupModel(secrets: secrets)
        card = Card(choices: choices, setup: setup)
        wasReady = setup.isReady
        super.init()
        pointer.lands = { [weak self] again in if self?.test == nil { Thud.play(again: again) } }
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
        note.model.$state.sink { [weak self] state in
            guard state == .starting || state == .listening else { self?.pointer.hide(); return }
            self?.pointer.show()
            self?.pointer.hears = state == .listening
        }.store(in: &following)
        recorder.onLevel = { [weak self] in self?.pointer.swell($0) }
        recorder.testAudio = test?.audio
        setup.onChange = { [weak self] in self?.permissionsChanged() }
        try? history.prune(now: Date())
        connect(card.model)
        card.onOpen = { [weak self] in self?.setup.refresh(); self?.showHistory(); self?.card.model.paused = IsSecureEventInputEnabled() }
        card.onClose = { [weak self] in self?.stopPicking() }
        permissionsChanged()
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.permissionsChanged() }
        }
        if let test { test.run(self); return }
        if !setup.isReady { openCard(); return }
        let login = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !login { note.show(.message(MacText.Card.title(key: choices.shortcut.name), good: true), for: 5) }
    }

    func applicationWillTerminate(_ notification: Notification) { pointer.hide() }

    /// Opening the app again, from anywhere, opens the card.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { NSApp.hide(nil); openCard(); return false }

    /// The same click may just have closed it, as a click outside the card.
    @objc private func iconClicked() {
        if card.model.isOpen { card.close() } else if Date().timeIntervalSince(card.closedAt) > 0.4 { openCard() }
    }

    func openCard() {
        guard !watcher.machine.isListening else { return }
        card.open(under: status?.button?.window?.frame)
    }

    private func permissionsChanged() {
        watcher.start()
        setIcon()
        if card.model.isOpen {
            showHistory()
            let paused = IsSecureEventInputEnabled()
            if card.model.paused != paused { card.model.paused = paused }
        }
        if setup.isReady, !wasReady { wasReady = true; card.close(); note.show(.message(MacText.Note.ready(key: choices.shortcut.name), good: true), for: 5) }
    }

    /// What the buttons in the card do.
    private func connect(_ model: CardModel) {
        model.pick = { [weak self] in self?.card.model.picking == true ? self?.stopPicking() : self?.startPicking() }
        model.copy = { [weak self] in self?.typer.leaveOnClipboard($0) }
        model.delete = { [weak self] id in try? self?.history.delete(id: id); self?.showHistory() }
        model.clear = { [weak self] in self?.clearHistory() }
        model.retry = { [weak self] id in self?.card.close(); self?.note.show(.writing); self?.write(id, for: nil) } // onto the clipboard
        model.turnOff = { NSApp.terminate(nil) }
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
        guard watcher.isRunning, !watcher.machine.isListening else { return }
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
    }

    private func limitPicking() {
        pickLimit?.invalidate()
        pickLimit = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.stopPicking() } }
    }

    private func stopPicking() {
        pickLimit?.invalidate()
        watcher.onPick = nil
        if card.model.picking { card.model.picking = false }
    }

    private func showHistory() {
        let entries = history.all().compactMap(Entry.init)
        if entries != card.model.entries { card.model.entries = entries }
    }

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
        talk += 1
        let mine = talk
        card.close()
        note.model.locked = false
        note.show(.starting)
        limit = Timer.scheduledTimer(withTimeInterval: Self.longest, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.watcher.timeUp() }
        }
        recorder.start { [weak self] ok in
            guard let self, self.talk == mine, self.watcher.machine.isListening else { return }
            guard ok else {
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
        startLive(mine)
        setIcon()
    }

    /// While the shortcut is held, the words are typed as they are said. After a tap nothing is sent until it is over.
    private func startLive(_ mine: Int) {
        let words = LiveWords(secrets: secrets, words: MacPrompt.words(in: folder.appendingPathComponent("words.txt")),
                              server: test?.server ?? URL(string: "https://api.openai.com/v1")!, testAudio: test?.audio)
        live = LiveTyping(words: words, typer: typer, show: { [weak self] in self?.note.hear($0) }, isFree: { [weak self] in self?.jobs == 0 })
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
        // Where the words go: the app in front when the talking stops.
        let target = NSWorkspace.shared.frontmostApplication?.processIdentifier
        note.show(.writing)
        recorder.stop { [weak self] clip in
            guard let self else { return }
            guard let clip, clip.seconds >= 0.3 else {
                if let clip { try? FileManager.default.removeItem(at: clip.url) }
                held?.stop()
                self.settle(nil)
                return
            }
            if !MochiPointer.drops { self.play("Pop") } // else it is heard when it lands
            defer { try? FileManager.default.removeItem(at: clip.url) }
            guard clip.peak > -55 else { held?.stop(); self.settle(.message(MacText.Note.silent, good: false)); return }
            do {
                var record = try self.history.begin(mimeType: "audio/mp4", rawMode: false)
                try self.history.appendAudio(try Data(contentsOf: clip.url), to: record.id)
                record.duration = clip.seconds
                record.status = .pending
                try self.history.update(record)
                if let held { self.end(held, record, for: target) } else { self.write(record.id, for: target) }
            } catch { held?.stop(); self.settle(.message(MacText.Note.cannotSave, good: false)) }
        }
    }

    private func throwAway() {
        limit?.invalidate()
        let typed = live?.hasTyped == true
        stopLive()
        setIcon()
        recorder.stop { clip in if let clip { try? FileManager.default.removeItem(at: clip.url) } }
        settle(.message(typed ? MacText.Note.stopped : MacText.Note.dropped, good: true), seconds: 1)
    }

    private func play(_ sound: String) { if test == nil { NSSound(named: sound)?.play() } }

    // MARK: Writing

    /// After holding: the words are typed already, but for the last ones. They stay as they were said.
    private func end(_ held: LiveTyping, _ record: DictationRecord, for target: pid_t?) {
        jobs += 1
        let before = lastJob
        lastJob = Task {
            await before?.value
            let end = await held.end()
            jobs -= 1
            @MainActor func keep(_ text: String) {
                var record = record
                record.raw = text
                record.status = text.isEmpty ? .empty : .done
                try? history.update(record)
                try? choices.savesHistory ? history.deleteAudio(for: record.id) : history.delete(id: record.id)
                if card.model.isOpen { showHistory() }
            }
            switch end {
            case .typed(""), .deliver(""): keep(""); settle(.message(MacText.Note.nothingHeard, good: false))
            case .typed(let text): keep(text); settle(nil)
            case .deliver(let text): keep(text); deliver(text, to: target)
            case .copy(let text): keep(text); deliver(text, to: nil)
            // From the recording, as after a tap. When a part is typed already, all of it goes on the clipboard
            case .order, .lost(midway: false): await run(record.id, for: target)
            case .lost(midway: true): await run(record.id, for: nil)
            }
        }
    }

    /// One after the other, so two quick dictations land in the order they were said.
    private func write(_ id: UUID, for target: pid_t?) {
        jobs += 1
        let before = lastJob
        lastJob = Task {
            await before?.value // which may have changed a setting
            jobs -= 1
            await run(id, for: target)
        }
    }

    private func run(_ id: UUID, for target: pid_t?) async {
        jobs += 1
        let reader = ScreenReader(typer: typer)
        let pipeline = MacPipeline(client: client, history: history, commands: commands,
                                   words: MacPrompt.words(in: folder.appendingPathComponent("words.txt")), choices: choices.now) { [weak self] in
            guard let target else { return Material() }
            let found = await reader.read(target)
            if let self, !self.watcher.machine.isListening { self.note.show(.working(found.kind)) }
            return found
        }
        let outcome = await pipeline.process(id)
        jobs -= 1
        // One that failed stays until it could be typed, or its words would be lost
        if !choices.savesHistory { if case .failed = outcome {} else { try? history.delete(id: id) } }
        defer { if card.model.isOpen { showHistory() } }
        switch outcome {
        case .type(let text): deliver(text, to: target)
        case .did(let result, let about): await deliver(result, about: about, to: target)
        case .nothing: settle(.message(MacText.Note.nothingHeard, good: false))
        case .failed(let error): settle(.message(error.macText, good: false), seconds: 6)
        }
    }

    /// Never into another app than the one it was said for.
    private func deliver(_ text: String, to target: pid_t?) {
        guard target != nil, target != ProcessInfo.processInfo.processIdentifier || test != nil, NSWorkspace.shared.frontmostApplication?.processIdentifier == target else {
            typer.leaveOnClipboard(text)
            settle(.message(MacText.Note.copied, good: true), seconds: 6)
            return
        }
        typer.type(Typer.needsSpace() ? " " + text : text)
        settle(nil)
    }

    /// An order: over the text it was about, or on the clipboard when that was asked or nothing else is safe.
    private func deliver(_ result: CommandResult, about: Material, to target: pid_t?) async {
        if result.place == .settings {
            choices.now = result.change.applied(to: choices.now)
            settle(.message(result.change.message, good: true), seconds: 4)
            return
        }
        if result.place == .cannot { settle(.message(result.text, good: false), seconds: 6); return }
        let text = about.dressed(result.text)
        func copy(_ message: String) { typer.leaveOnClipboard(result.text); settle(.message(message, good: true), seconds: 6) }
        if result.place == .clipboard { copy(MacText.Note.copied); return }
        guard let target, NSWorkspace.shared.frontmostApplication?.processIdentifier == target,
              about.editable != .no || about.kind == .nothing else {
            copy(MacText.Note.copied)
            return
        }
        let reader = ScreenReader(typer: typer)
        switch about.kind {
        case .nothing: // like dictation, at the cursor
            if about.editable == .yes { deliver(text, to: target); return }
        case .selection:
            guard await reader.stillSelected(target, about.text) else { copy(MacText.Note.changed); return }
        case .box:
            guard await reader.selectBox(target, holding: about.text) else { copy(MacText.Note.changed); return }
        }
        if about.kind != .nothing { card.model.replaced = about.text }
        if about.editable != .yes {
            typer.typeAndKeep(text)
            settle(.message(MacText.Note.doneAndCopied, good: true), seconds: 3)
        } else {
            typer.type(text)
            settle(.message(MacText.Note.done, good: true), seconds: 3)
        }
    }

    /// What the pointer says once a dictation is over, unless the next one is already running.
    private func settle(_ message: TalkModel.State?, seconds: Double = 4) {
        guard !watcher.machine.isListening else { return }
        if let message { note.show(message, for: seconds) } else { note.show(jobs > 0 ? .writing : .hidden) }
    }

    // MARK: Icon and menu

    private func setIcon() {
        let listening = watcher.machine.isListening
        let name = !watcher.isRunning || setup.savedKey == nil && test == nil ? "exclamationmark.triangle" : listening ? "mic.fill" : "mic"
        guard name != icon else { return }
        icon = name
        status?.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: Strings.App.name)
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
