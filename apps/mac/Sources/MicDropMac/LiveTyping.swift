import AppKit
import DictationCore

/// Cuts what is heard into pieces that can be typed for good. Nothing that was typed is ever taken back, so a word goes out
/// when it is whole: at the next space, at a pause, or at the end.
struct LiveText {
    enum Moment { case talking, pause, end }
    private(set) var typed = ""

    /// What has to be typed now, after what was typed before.
    mutating func next(_ heard: String, _ moment: Moment) -> String {
        var ready = Substring(heard)
        if moment == .talking { ready = ready[..<(ready.lastIndex(where: \.isWhitespace) ?? ready.startIndex)] }
        // What a dash becomes depends on what comes after it
        if moment != .end { while let last = ready.last, last.isWhitespace || "—―⸺⸻".contains(last) { ready.removeLast() } }
        let shown = LiveWords.shown(String(ready))
        if shown.hasPrefix(typed) {
            defer { typed = shown }
            return String(shown.dropFirst(typed.count))
        }
        // A word that was typed at a pause went on after it: leave it, and go on with the next one
        let words = shown.split(separator: " "), known = typed.split(separator: " ").count
        guard words.count > known else { return "" }
        let more = " " + words[known...].joined(separator: " ")
        typed += more
        return more
    }
}

/// While the shortcut is held, the words go into the app in front as they are said, just as they were heard. Only an order
/// ("mic drop, …") is not typed.
@MainActor
final class LiveTyping {
    /// How words can go into the box with the cursor.
    enum Route {
        /// As from a keyboard, word by word. Only in browsers and apps made like one: the Mac corrects what is typed in
        /// other apps ("teh"), which would spoil Hinglish.
        case keys
        /// By pasting, a few words at a time.
        case paste
        /// The cursor is not in a box, or the app doesn't say. Letters could be shortcuts there (in Gmail "e" archives), so
        /// the words are shown next to the microphone, and pasted at the end.
        case show
    }
    /// `typed`, `kept`: also on the clipboard, as the app doesn't say that its box took the words.
    /// `order`: all of it. `orderAfter`: it came after other words, which `isTyped` says are in the box already.
    enum End: Equatable { case order, orderAfter(String, isTyped: Bool), typed(String, kept: Bool), copy(String), deliver(String), lost(midway: Bool) }

    /// Words stand still for this long: a pause.
    private static let pause: TimeInterval = 0.7

    private let words: LiveWords
    private let typer: Typer
    private let show: (String) -> Void
    private let isFree: () -> Bool
    private let start: Task<Place?, Never>
    private var place: Place?
    private var finding: Task<Route, Never>?
    private var finishing: Task<(text: String, isWhole: Bool), Never>?
    private var route: Route?
    private var heard = ""
    private var text = LiveText()
    private var beginning = Trigger.Beginning.maybe
    private var moved = false        // another app or box: nothing more is typed
    private var ended = false
    private var lastPaste = Date.distantPast
    private var later: DispatchWorkItem?
    private var typing: Task<Void, Never>?   // one piece after the other
    private var next: LiveText.Moment?       // more was heard while one was typed

    /// `start`: where the cursor was when the key went down. `show`: puts words next to the microphone. `isFree`: false while
    /// an earlier dictation still has to be typed.
    init(words: LiveWords, typer: Typer, start: Task<Place?, Never>, show: @escaping (String) -> Void, isFree: @escaping () -> Bool) {
        self.words = words
        self.typer = typer
        self.start = start
        self.show = show
        self.isFree = isFree
        words.onText = { [weak self] in self?.hear($0) }
        words.prepare()
    }

    /// The shortcut is held, so this is not a tap.
    func hold() {
        words.send()
        let task = Task { () -> Route in
            place = await start.value
            guard let place, place.isBox, !place.isPassword else { return .show }
            return place.isWeb ? .keys : .paste
        }
        finding = task
        Task { route = await task.value; if !ended { step(.talking) } }
    }

    var isHeld: Bool { finding != nil }
    var hasTyped: Bool { !text.typed.isEmpty }

    /// A tap, or Esc. What was typed stays.
    func stop() { ended = true; later?.cancel(); words.stop() }

    /// The shortcut was let go: the microphone stops at once, also when an earlier dictation is still being typed.
    func release() {
        ended = true
        later?.cancel()
        finishing = Task { await words.finish() }
    }

    /// Types the last words too.
    func end() async -> End {
        await typing?.value
        guard let last = await finishing?.value, last.isWhole else { return .lost(midway: hasTyped) }
        heard = last.text
        route = await finding?.value
        if beginning == .maybe { beginning = Trigger.beginning(of: heard, whole: true) }
        if beginning == .order { return .order }
        let all = LiveWords.shown(heard)
        if let call = Trigger.call(in: heard), !call.before.isEmpty {
            if route == .show { return .orderAfter(heard, isTyped: false) }
            await pasteIsRead()
            await type(.end, call.before)
            if moved { return .copy(all) }
            await pasteIsRead()
            return .orderAfter(heard, isTyped: hasTyped)
        }
        if route == .show { return .deliver(all) }
        await pasteIsRead()
        await type(.end)
        if moved { return .copy(all) }
        guard place?.editable != .yes, hasTyped else { return .typed(text.typed, kept: false) }
        await pasteIsRead()
        typer.leaveOnClipboard(text.typed)
        return .typed(text.typed, kept: true)
    }

    private func pasteIsRead() async {
        if route == .paste { try? await Task.sleep(for: .seconds(max(0, Typer.pasteTime - Date().timeIntervalSince(lastPaste)))) }
    }

    private func hear(_ all: String) {
        guard !ended else { return }
        heard = all
        step(.talking)
        again(after: Self.pause, .pause)
    }

    private func again(after seconds: TimeInterval, _ moment: LiveText.Moment) {
        later?.cancel()
        let work = DispatchWorkItem { [weak self] in if let self, !self.ended { self.step(moment) } }
        later = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func step(_ moment: LiveText.Moment) {
        guard let route, !heard.isEmpty else { return }
        if beginning == .maybe { beginning = Trigger.beginning(of: heard, whole: false) }
        if beginning == .order || beginning == .words && route == .show { show(LiveWords.shown(heard)); return }
        guard beginning == .words, isFree() else { return }
        if Trigger.words(of: heard).isCalled { show(LiveWords.shown(heard)) } // an order from here on: only the words before it are typed
        let wait = Typer.pasteTime - Date().timeIntervalSince(lastPaste)
        if route == .paste, wait > 0 { if moment == .pause { again(after: wait, .pause) }; return }
        guard typing == nil else { next = moment; return }
        typing = Task {
            await type(moment)
            typing = nil
            if let more = next, !ended { next = nil; step(more) }
        }
    }

    /// `said`: only so much of what was heard.
    private func type(_ moment: LiveText.Moment, _ said: String? = nil) async {
        var after = text
        var more = after.next(said ?? (moment == .end ? heard : Trigger.words(of: heard).ready), moment)
        guard !more.isEmpty, !moved, let place else { return }
        let (landing, needsSpace) = await ScreenReader.landing(for: place)
        guard moment == .end || !ended else { return } // Esc, or `end` types the rest
        guard landing != .copy, Place.isOpen(place.app) else { moved = true; return }
        if text.typed.isEmpty, needsSpace { more = " " + more }
        text = after
        if route == .keys { Typer.write(more) } else { typer.type(more); lastPaste = Date() }
    }
}
