import CoreGraphics
import DictationCore
import Foundation

/// Writes along while somebody talks to a box: one from the first word to the pause when MicDrop listens by itself, and one from
/// tap to tap. Then the whole text is put in place of it (`put`). Only in boxes that tell what stands before the cursor, and only as long as
/// that is what was written here: nothing of somebody else is ever changed.
@MainActor
final class BoxWriter {
    /// Nothing new was heard for this long: the last word is whole, and so is the phrase.
    static let stands: TimeInterval = 0.7

    /// One phrase in English: `said` and `written` came before it. Nil when it didn't work.
    typealias Translate = (_ phrase: String, _ said: String, _ written: String) async -> String?

    private let line: any LiveLine
    private let place: Task<Place?, Never>
    private let hands: any BoxHands
    private let translate: Translate
    /// All of it anew, at a pause that isn't the end. `written`: how it is in the box. Nil when it didn't work.
    typealias Tidy = (_ said: String, _ written: String) async -> String?
    private let tidy: Tidy?
    private var tidied = 0          // so much of what was heard was looked at in a pause
    private var right = 0           // and so much of it was put right
    private var isTidying = false
    private var isSending = false   // Return waits for the end
    /// What was heard, once it can't be written along.
    private let shows: (String) -> Void
    /// What may be gone on with. Asked when the first words are there.
    private let before: () -> BoxText?
    /// False while something that was said earlier still has to be written.
    private let isFree: () -> Bool
    /// When a finger last clicked or pressed a key.
    private let touchedAt: () -> TimeInterval
    /// For so long after that, nobody can tell where the cursor is.
    static let calm: TimeInterval = 0.4
    private var phrases: Phrases
    private var heard = "", heardAt: TimeInterval = 0
    private var beginning = Trigger.Beginning.maybe
    private var ended = false
    private var at: Place?          // the box, as it was last
    private var isElsewhere = false { didSet { if isElsewhere, !ended { shows(LiveWords.shown(heard)) } } } // the cursor, or somebody types: nothing more is written along
    private var text: BoxText?
    private var base = ""           // what stood there already when this one began
    private var startsWithSpace = false // not part of the text: it stays when that goes
    private var working: Task<Void, Never>?
    private var later: DispatchWorkItem?
    private var finishing: Task<(text: String, isWhole: Bool), Never>?

    init(line: any LiveLine, place: Task<Place?, Never>, hands: any BoxHands, english: Bool, before: @escaping () -> BoxText?, isFree: @escaping () -> Bool, touchedAt: @escaping () -> TimeInterval,
         shows: @escaping (String) -> Void = { _ in }, tidy: Tidy? = nil, translate: @escaping Translate) {
        self.touchedAt = touchedAt
        self.line = line; self.place = place; self.hands = hands; self.shows = shows; self.tidy = tidy; self.before = before; self.isFree = isFree; self.translate = translate
        phrases = Phrases(english: english)
        line.onText = { [weak self] in self?.hear($0) }
        line.open()
    }

    /// The sound, for the line.
    var sink: @Sendable (Data) -> Void { { [line] in line.add($0) } }

    /// Something of what is being said is in the box.
    var hasWritten: Bool { text.map { $0.written != base } ?? false }
    /// "Mic drop, …"
    var isOrder: Bool { beginning == .order }

    // MARK: While it is said

    private func hear(_ all: String) {
        guard !ended else { return }
        heard = all
        heardAt = ProcessInfo.processInfo.systemUptime
        if isElsewhere { shows(LiveWords.shown(heard)); return }
        work()
        again(after: Self.stands)
    }

    private func again(after seconds: TimeInterval) {
        later?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.work() }
        later = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func work() {
        guard !ended, !isElsewhere, working == nil, !heard.isEmpty else { return }
        if beginning == .maybe { beginning = Trigger.beginning(of: heard, whole: false) }
        guard beginning == .words else { return }
        guard isFree() else { again(after: 0.1); return }
        let quiet = ProcessInfo.processInfo.systemUptime - heardAt
        guard let piece = phrases.next(heard, stands: quiet > Self.stands - 0.05) else { putRight(quiet); return }
        working = Task {
            let ok = await write(piece, of: heard)
            working = nil
            if ok { work(); if !ended { again(after: Self.stands) } }
        }
    }

    /// A pause: what is there is looked at once more. When somebody goes on meanwhile, the next words wait for that.
    private func putRight(_ quiet: TimeInterval) {
        guard let tidy, hasWritten, phrases.used > tidied, phrases.used <= 3 * BoxText.long else { return }
        guard quiet > PauseFinder.pause - 0.05 else { again(after: PauseFinder.pause - quiet); return }
        tidied = phrases.used
        isTidying = true
        let said = String(heard.prefix(phrases.used)), written = text?.written ?? ""
        working = Task {
            let whole = await tidy(said, written)
            isTidying = false
            if !ended || isSending, let whole, !whole.isBlank, await change(to: whole) { right = tidied }
            working = nil
            if !ended { work(); again(after: Self.stands) }
        }
    }

    /// False when it isn't in the box: what comes at the end writes it then.
    private func write(_ piece: Phrases.Piece, of heard: String, atTheEnd: Bool = false) async -> Bool {
        guard await stand() || atTheEnd && text != nil else { isElsewhere = true; return false }
        var words = LiveWords.shown(piece.text)
        if !piece.isReady {
            let said = [text?.said ?? "", String(heard.prefix(phrases.used))].joined(separator: " ")
            guard let english = await translate(piece.text, said, text?.written ?? "") else { return false }
            words = LiveWords.shown(english)
            // Only filling words: nothing to write
            if words.allSatisfy({ !$0.isLetter && !$0.isNumber }), piece.text.contains(where: \.isLetter) { phrases.take(piece); return true }
        }
        guard atTheEnd || !ended else { return false }
        if phrases.english, text?.written.last(where: { !$0.isWhitespace }).map({ ".!?".contains($0) }) ?? true { words = words.prefix(1).uppercased() + words.dropFirst() }
        guard await change(to: BoxText.joined(text?.written ?? "", words), fromAfar: atTheEnd) else { isElsewhere = true; return false }
        phrases.take(piece)
        return true
    }

    // MARK: Once it is said

    /// The pause, or the shortcut: the line gets no more sound, and tells its last words. `last`: the end of the sound still comes.
    /// `sending`: Return, which waits for `writeRest`. What is looked at right now isn't too late for that.
    func release(sending: Bool = false, after last: @escaping @MainActor () async -> Void = {}) {
        isSending = sending
        end()
        finishing = Task { [line] in await last(); return await line.finish() }
    }

    /// What is still looked at would come too late.
    private func end() { ended = true; later?.cancel(); if isTidying, !isSending { working?.cancel() } }

    /// Nothing more is written. What is there stays.
    func leave() { isSending = false; end(); line.close() }

    /// Esc, or it was said for somebody else: what was written along goes away again.
    @discardableResult func drop() -> Task<Void, Never> {
        leave()
        return Task { await working?.value; if hasWritten { _ = await change(to: base) } }
    }

    /// What stands there now, with what was said before this one. Nil: nothing that can be changed.
    func soFar() async -> BoxText? {
        await working?.value
        let isHere = await stand()
        guard let text, !text.written.isBlank else { return nil }
        guard !isHere else { return text }
        return await hands.holds(text.written, at: text.start, in: text.place, patient: false) ? text : nil
    }

    /// The whole text, from the first word that may still change. Only the part that is different is written again.
    func put(_ whole: String) async -> Bool {
        await working?.value
        return await change(to: whole, fromAfar: true)
    }

    /// What was said and isn't in the box yet. False when the line lost some of it, or the cursor is somewhere else.
    /// `tidying`: what wasn't put right at a pause is now, from the words that were heard. That is quicker than from the recording,
    /// and somebody waits for it. Not for a long text.
    func writeRest(tidying: Bool = false) async -> Bool {
        await working?.value
        guard let (all, isWhole) = await finishing?.value, isWhole, !isOrder else { return false }
        if tidying, tidy == nil || all.count > 3 * BoxText.long { return false }
        // The last answer may have other letters than the ones before it, so words are counted
        let known = heard.prefix(phrases.used).split(whereSeparator: \.isWhitespace).count
        let rest = all.split(whereSeparator: \.isWhitespace).dropFirst(known).joined(separator: " ")
        let isRight = rest.isEmpty && phrases.used == right
        phrases = Phrases(english: phrases.english)
        while let piece = phrases.next(rest, stands: true) { guard await write(piece, of: rest, atTheEnd: true) else { return false } }
        // Without an answer it stays as it was said. Nothing is left of it when it was only "um"
        if tidying, !isRight, hasWritten, let whole = await tidy?(all, written), !whole.isBlank || all.split(whereSeparator: \.isWhitespace).count < 6 {
            _ = await change(to: whole, fromAfar: true)
        }
        if isSending, !isRight { _ = await stand() } // the app has put it in, or it was changed by hand
        return true
    }

    /// Letter by letter as it was written in the box.
    var written: String { text?.written ?? "" }

    /// Everything that was heard, for History.
    func everything() async -> String { await finishing?.value.text ?? heard }

    /// As it is at the end, to go on with. `said`: all of it.
    func result(_ said: String, _ record: UUID) -> BoxText? {
        guard var text else { return nil }
        text.said = said
        text.records.append(record)
        text.at = ProcessInfo.processInfo.systemUptime
        return text
    }

    // MARK: The box

    /// What was written stands right before the cursor, or there is a box to begin in.
    private func stand() async -> Bool {
        if let old = text {
            guard let now = await hands.holds(old.written, in: old.place, patient: true) else { return false }
            text?.place = now
            at = now
            return true
        }
        let first = await place.value
        guard let place = at ?? first, place.isBox, !place.isPassword else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        if let old = before(), old.place.app == place.app, old.goesOn(at: now), let now = await hands.holds(old.written, in: old.place, patient: now - old.at < 2) {
            text = old
            text?.place = now
            at = now
            base = old.written
            return true
        }
        let (landing, needsSpace) = await hands.landing(for: place)
        guard landing == .type, let now = await hands.holds("", in: place, patient: true), let cursor = await hands.cursor(in: now) else { return false }
        text = BoxText(place: now, start: cursor.location + (needsSpace ? 1 : 0))
        at = now
        startsWithSpace = needsSpace
        return true
    }

    /// Asked anew right before anything is written: the cursor may have moved since. `fromAfar`: then it is changed where it
    /// stands, and the cursor goes back.
    private func change(to new: String, fromAfar: Bool = false) async -> Bool {
        // Whoever goes on typing for longer than that has the keyboard for themselves
        for _ in 0..<30 where isTouched { try? await Task.sleep(for: .milliseconds(100)) }
        let isHere = await stand()
        guard let old = text, isHere || fromAfar, !isTouched else { return false }
        let isWeb = old.place.isWeb
        var (gone, more) = BoxText.change(old.written, to: new)
        if startsWithSpace, !more.isEmpty { more = " " + more }
        guard !gone.isEmpty || !more.isEmpty else { return true }
        var back: CFRange?
        if !isHere {
            guard let cursor = await hands.cursor(in: old.place), await hands.holds(old.written, at: old.start, in: old.place, patient: false) else { return false }
            back = cursor
        }
        if !gone.isEmpty || !isHere {
            guard await hands.select(gone, at: old.start + old.written.utf16.count - gone.utf16.count, in: old.place) else { return false }
            if isWeb { try? await Task.sleep(for: .milliseconds(40)) } // the page notices a moment later what is selected
        }
        guard hands.isOpen(old.place.app), !isTouched else {
            // Nothing stays selected, or the next key would write over it
            if !gone.isEmpty || !isHere { await hands.select(back ?? CFRange(location: old.start + old.written.utf16.count, length: 0), in: old.place) }
            return false
        }
        if more.isEmpty { hands.delete() } else { hands.write(more, in: old.place) }
        startsWithSpace = false
        text?.written = new
        if var back, await isIn(new, old) {
            if back.location >= old.start + old.written.utf16.count { back.location += new.utf16.count - old.written.utf16.count }
            await hands.select(back, in: old.place)
        }
        return true
    }

    /// The app has put it in: it is there, and the cursor is at its end. A key that comes after the cursor went back would
    /// do its work in the wrong place.
    private func isIn(_ new: String, _ old: BoxText) async -> Bool {
        for _ in 0..<20 {
            if let cursor = await hands.cursor(in: old.place), cursor.length == 0, cursor.location == old.start + new.utf16.count,
               new.isEmpty ? true : await hands.holds(new, at: old.start, in: old.place, patient: false) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private var isTouched: Bool { ProcessInfo.processInfo.systemUptime - touchedAt() < Self.calm }
}
