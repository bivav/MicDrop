import AppKit
import Carbon.HIToolbox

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
    enum End: Equatable { case order, typed(String), copy(String), deliver(String), lost(midway: Bool) }

    /// Words stand still for this long: a pause.
    private static let pause: TimeInterval = 0.7

    private let words: LiveWords
    private let typer: Typer
    private let show: (String) -> Void
    private let isFree: () -> Bool
    private var target: pid_t?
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

    /// `show`: puts words next to the microphone. `isFree`: false while an earlier dictation still has to be typed.
    init(words: LiveWords, typer: Typer, show: @escaping (String) -> Void, isFree: @escaping () -> Bool) {
        self.words = words
        self.typer = typer
        self.show = show
        self.isFree = isFree
        words.onText = { [weak self] in self?.hear($0) }
        words.prepare()
    }

    /// The shortcut is held, so this is not a tap.
    func hold() {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        target = pid
        words.send()
        let task = Task { () -> Route in if let pid { await ScreenReader.route(into: pid) } else { .show } }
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
        guard let last = await finishing?.value, last.isWhole else { return .lost(midway: hasTyped) }
        heard = last.text
        route = await finding?.value
        if beginning == .maybe { beginning = Trigger.beginning(of: heard, whole: true) }
        if beginning == .order { return .order }
        let all = LiveWords.shown(heard)
        if route == .show { return .deliver(all) }
        if route == .paste { try? await Task.sleep(for: .seconds(max(0, Typer.pasteTime - Date().timeIntervalSince(lastPaste)))) }
        type(.end)
        return moved ? .copy(all) : .typed(text.typed)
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
        let wait = Typer.pasteTime - Date().timeIntervalSince(lastPaste)
        if route == .paste, wait > 0 { if moment == .pause { again(after: wait, .pause) }; return }
        type(moment)
    }

    private func type(_ moment: LiveText.Moment) {
        var after = text
        var more = after.next(heard, moment)
        guard !more.isEmpty, !moved else { return }
        guard let target, NSWorkspace.shared.frontmostApplication?.processIdentifier == target, !IsSecureEventInputEnabled(),
              route != .keys || ScreenReader.takesKeys(target) else { moved = true; return }
        if text.typed.isEmpty, Typer.needsSpace() { more = " " + more }
        text = after
        if route == .keys { Typer.write(more) } else { typer.type(more); lastPaste = Date() }
    }
}
