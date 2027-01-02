import DictationCore
import Foundation

/// Listens by itself while the cursor is in a text box, when that is turned on. After every pause what was said is handed on
/// to be written, and it goes on listening. When to listen is decided by `AppController.keepUp`. The sound stays in a file of its own until someone talks; then it belongs to
/// History, like every other dictation.
@MainActor
final class BoxListener {
    enum State { case off, opening, quiet, talking }
    /// Something that is being said: the box that had the cursor when it began, and who writes along.
    struct Said {
        var record: DictationRecord
        let place: Task<Place?, Never>
        let writer: BoxWriter?
    }
    /// The quiet before the first word goes along with it, but no more than this: then the next file begins.
    nonisolated static let fresh: TimeInterval = 15
    /// After the last letter that was typed. Until then every sound is the keyboard, or not meant for the box.
    static let typing: TimeInterval = 0.6

    private(set) var state = State.off { didSet { if state != oldValue { onChange(state) } } }
    var isOn: Bool { state != .off }

    var onChange: (State) -> Void = { _ in }
    /// Something to write, and the box it was said for. The last one: the microphone went away, so the end may be missing.
    var onSaid: (Said, Bool) -> Void = { _, _ in }
    /// Someone begins to talk there: who writes along, if anybody does.
    var alongside: (Task<Place?, Never>) -> BoxWriter? = { _ in nil }
    var onTrouble: (String) -> Void = { _ in }
    /// In a call the words are for somebody else.
    var isInCall: () -> Bool = { Call.isOn }
    var find: (pid_t) async -> Place = { await ScreenReader.place(in: $0) }

    private let recorder: Recorder
    private let ear: any Listening
    private let history: HistoryStore
    private let folder: URL
    private let fresh: TimeInterval
    private var finder = PauseFinder()
    private var typedAt: TimeInterval = 0
    /// When somebody was heard last.
    private(set) var heardAt: TimeInterval = 0
    private var round = 0 // goes up when it starts and stops, so a late answer of the microphone is ignored
    private var box: Place?
    private var file: URL?
    private var since: TimeInterval = 0 // when this state began
    private var said: Said?

    init(recorder: Recorder, ear: any Listening, history: HistoryStore, folder: URL, fresh: TimeInterval = BoxListener.fresh) {
        self.recorder = recorder; self.ear = ear; self.history = history; self.folder = folder; self.fresh = fresh
        try? FileManager.default.removeItem(at: folder) // left there by a crash: nobody was talking
    }

    func listen(in place: Place) {
        guard state == .off, !isInCall() else { return }
        round += 1
        box = place
        finder = PauseFinder()
        let mine = round, file = newFile()
        self.file = file
        state = .opening
        ear.listen(for: .words) { [weak self] in self?.hear($0) }
        recorder.start(into: file, ended: ended(mine)) { [weak self] ok in
            guard let self, self.round == mine else { return }
            guard ok else { self.stop(); self.onTrouble(MacText.Note.noMicrophone); return }
            self.since = ProcessInfo.processInfo.systemUptime
            self.state = .quiet
        }
    }

    /// The cursor went into another box, or this one has another label now. The microphone stays on, and what was being said for
    /// the one before is written now.
    func move(to place: Place) {
        guard let old = box else { return }
        box = place
        let isOther = place.app != old.app || place.focus.flatMap({ new in old.focus.map { !CFEqual($0, new) } }) ?? true
        // Who writes along may have changed the label by that, and looks for itself whether it is still the same text
        if isOther || place.label != old.label && said?.writer?.hasWritten != true { finish() }
    }

    /// Somebody types, so nobody is talking to the box. What was said until now is written.
    func rest() {
        typedAt = ProcessInfo.processInfo.systemUptime
        finish()
    }

    /// What is being said is still written, unless it is dropped. When nobody talks, nothing is left of it.
    func stop(dropping: Bool = false, wasCut: Bool = false) {
        guard isOn else { return }
        round += 1
        let said = said, file = file
        self.said = nil; self.file = nil; box = nil
        ear.pass(to: nil)
        if dropping, let said { said.writer?.drop(); try? history.delete(id: said.record.id) } else { said?.writer?.release() }
        state = .off
        ear.stop(.words)
        recorder.stop { [weak self] clip in
            if let self, let said, !dropping { self.hand(said, file, clip, wasCut) } else { Self.remove(file) }
        }
    }

    /// Doesn't wait for the pause: what was said until now is written, and it goes on listening. `done`: it is handed on, or
    /// there was nothing.
    func finish(_ done: @escaping () -> Void = {}) {
        guard state == .talking else { done(); return }
        finder.end()
        write(ProcessInfo.processInfo.systemUptime, done)
    }

    /// MicDrop is closing. What was being said waits in History.
    func close() {
        round += 1
        ear.stop(.words)
        recorder.close()
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: What is heard

    private func hear(_ heard: Heard) {
        guard state == .quiet || state == .talking else { return }
        let now = heard.at, moment = finder.hear(heard.speech, heard.level, at: now)
        guard now - typedAt > Self.typing else { finder.end(); return }
        if state == .talking { heardAt = now }
        switch moment {
        case .voice: begin(now)
        case .pause: write(now)
        case .nothing:
            // Where it is never calm, a word that just began may lose its first sound
            if state == .quiet, now - since > fresh, finder.isCalm || now - since > 2 * fresh { startAfresh(now) }
            if state == .talking, now - since > AppController.longest { write(now) }
        }
    }

    private func startAfresh(_ now: TimeInterval) {
        let mine = round, old = file, next = newFile()
        file = next
        since = now
        recorder.turn(into: next, ended: ended(mine)) { [weak self] _, ok in
            Self.remove(old)
            guard let self, !ok, self.round == mine else { return }
            self.stop()
            self.onTrouble(MacText.Note.noMicrophone)
        }
    }

    private func begin(_ now: TimeInterval) {
        guard let box, said == nil else { return }
        guard let record = try? history.begin(mimeType: Recorder.mimeType, rawMode: false) else {
            stop()
            onTrouble(MacText.Note.cannotSave)
            return
        }
        keep(file, for: record)
        let find = find, place = Task { () -> Place? in let now = await find(box.app); return now.isBox ? now : box }
        let writer = alongside(place)
        said = Said(record: record, place: place, writer: writer)
        if let writer { ear.pass(to: writer.sink) }
        since = now
        state = .talking
    }

    /// The next file listens before this one ends, so no word is lost between them.
    private func write(_ now: TimeInterval, _ done: @escaping () -> Void = {}) {
        guard let said, !isInCall() else { stop(dropping: true); done(); return }
        let mine = round, old = file, next = newFile()
        ear.pass(to: nil)
        said.writer?.release()
        self.said = nil
        file = next
        since = now
        state = .quiet
        recorder.turn(into: next, ended: ended(mine)) { [weak self] clip, ok in
            guard let self else { return }
            self.hand(said, old, clip, false)
            done()
            if !ok, self.round == mine { self.stop(); self.onTrouble(MacText.Note.noMicrophone) }
        }
    }

    private func hand(_ said: Said, _ file: URL?, _ clip: Clip?, _ wasCut: Bool) {
        var said = said, record = said.record
        keep(file, for: record)
        Self.remove(file)
        guard let clip, clip.peak > -55 else { said.writer?.leave(); try? history.delete(id: record.id); return }
        record.duration = clip.seconds
        record.status = .pending
        do { try history.update(record) } catch { onTrouble(MacText.Note.cannotSave); return }
        said.record = record
        onSaid(said, wasCut)
    }

    private func ended(_ mine: Int) -> @MainActor @Sendable () -> Void {
        { [weak self] in if let self, self.round == mine { self.stop(wasCut: true) } }
    }

    // MARK: Files

    private func newFile() -> URL {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder.appendingPathComponent(UUID().uuidString + ".aac")
    }

    /// The same file under a second name in History, so what is being said is safe from now on, also from a crash.
    private func keep(_ file: URL?, for record: DictationRecord) {
        let place = history.audioURL(for: record.id), files = FileManager.default
        guard let file, files.fileExists(atPath: file.path),
              (try? place.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 0 else { return }
        try? files.removeItem(at: place)
        do { try files.linkItem(at: file, to: place) } catch { try? files.copyItem(at: file, to: place) }
    }

    private static func remove(_ file: URL?) { if let file { try? FileManager.default.removeItem(at: file) } }
}
