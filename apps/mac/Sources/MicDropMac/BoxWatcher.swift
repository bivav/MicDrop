import AppKit

/// Which box somebody can write in now, from what the app in front tells again and again.
struct CursorTrack {
    enum Click { case none, inside, outside }

    private(set) var last: Place?
    private var silent = 0          // how often the app gave no answer
    /// Something else was clicked, and the cursor stayed.
    private var isOut = false

    var box: Place? { last.flatMap { Self.counts($0) && !isOut ? $0 : nil } }

    static func counts(_ place: Place) -> Bool { place.isBox && place.editable == .yes && !place.isPassword }

    /// The app in front says that the cursor is here now.
    mutating func see(_ place: Place, _ click: Click = .none) {
        // A page that draws itself again has no box for a moment, or doesn't say what can be done with it
        if place.app == last?.app, silent < 2, place.focus == nil ? last?.focus != nil : box != nil && Self.isUnclear(place, last) { silent += 1; return }
        silent = 0
        let before = last
        last = place // also when only its label is new, as in an app that has one box for all chats
        guard let before, before.app == place.app, before.label == place.label, let old = before.focus, let new = place.focus, CFEqual(old, new) else {
            isOut = false
            return
        }
        // Many apps leave the cursor where it was then, but whoever clicks somewhere else is done with the box
        if click != .none { isOut = click == .outside }
    }

    private static func isUnclear(_ place: Place, _ last: Place?) -> Bool {
        guard place.editable == .unknown, !place.isPassword, let old = last?.focus, let new = place.focus else { return false }
        return CFEqual(old, new)
    }

    /// Whoever types there isn't done with it.
    mutating func types() { isOut = false }
    /// The app hangs, so it can't tell that the cursor left.
    mutating func lose() { last = nil; silent = 0; isOut = false }
}

/// Notices which text box has the cursor, in whatever app is in front. Only while listening by itself is turned on. Apps don't
/// tell reliably, so the one in front is asked, three times a second: which box has the cursor, never what is in it.
@MainActor
final class BoxWatcher {
    static let pause: TimeInterval = 0.3

    /// A click this close to a box is still for it: the edge around the text, and the buttons below.
    static let edge: CGFloat = 50

    /// After every look, whether something changed or not.
    var onLook: () -> Void = {}
    /// Whoever types isn't talking. Which key it was is not kept.
    var onTyping: () -> Void = {}
    /// When a finger last clicked or pressed any key. An app tells a moment later where the cursor is by then.
    private(set) var touchedAt: TimeInterval = 0
    private var timer: Timer?
    private var monitors: [Any] = []
    private var switches: (any NSObjectProtocol)?
    private var track = CursorTrack()
    private var click: CGPoint?     // not looked at yet
    private var front: (app: pid_t, since: TimeInterval) = (0, 0)
    private var woke: TimeInterval = 0
    private var asking: (app: pid_t, since: TimeInterval)?
    private var round = 0           // goes up with every question, so a late answer of the app before is ignored

    /// The box somebody can write in now.
    var box: Place? { track.box }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.pause, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        timer.tolerance = Self.pause / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                let place = event.cgEvent?.location
                MainActor.assumeIsolated { self?.touchedAt = ProcessInfo.processInfo.systemUptime; self?.click = place; self?.lookSoon() }
            },
            NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let key = event.cgEvent, key.getIntegerValueField(.eventSourceUserData) != Typer.mark else { return }
                let types = Self.isTyping(key)
                MainActor.assumeIsolated {
                    self?.touchedAt = ProcessInfo.processInfo.systemUptime
                    if types { self?.track.types(); self?.onTyping() }
                }
            }].compactMap { $0 }
        switches = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        look()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        monitors.forEach(NSEvent.removeMonitor)
        if let switches { NSWorkspace.shared.notificationCenter.removeObserver(switches) }
        switches = nil; monitors = []; click = nil; asking = nil; round += 1
        track.lose()
    }

    /// A key that writes, and one that a finger pressed. Return, Delete, Esc and the arrows aren't: sending what was said, or
    /// putting a word right, goes together with talking.
    nonisolated static func isTyping(_ key: CGEvent) -> Bool {
        key.getIntegerValueField(.eventSourceUserData) != Typer.mark && Shortcut.writes(key.getIntegerValueField(.keyboardEventKeycode), key.flags)
    }

    /// The app needs a moment to put the cursor where it was clicked.
    private func lookSoon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.look() } }

    private func look() {
        guard timer != nil, let app = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if front.app != app { front = (app, now) }
        if let asking, asking.app == app {
            // An app that hangs doesn't tell that the cursor left. Then the microphone is better off
            if box != nil, now - asking.since > (box?.app == app ? 3 : 0.5) { track.lose(); onLook() }
            return
        }
        asking = (app, now)
        round += 1
        // Just come to the front, or silent for long: it may have stopped answering
        let mine = round, click = click, wakes = now - front.since < 1.5 || now - woke > 10
        if wakes { woke = now }
        self.click = nil
        Task {
            let isOurs = app == ProcessInfo.processInfo.processIdentifier && !Self.looksAtItself
            let place = isOurs ? Place(app: app) : await ScreenReader.glance(at: app, wakes: wakes)
            var clicked = CursorTrack.Click.none
            if let click, let focus = place.focus, CursorTrack.counts(place) {
                clicked = await ScreenReader.covers(focus, click, in: app, edge: Self.edge) ? .inside : .outside
            }
            guard timer != nil else { return }
            guard round == mine else { if self.click == nil { self.click = click }; return }
            asking = nil
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app else { look(); return } // the other one is asked now
            track.see(place, clicked)
            onLook()
        }
    }

    /// For the self-test, which types into its own window.
    static var looksAtItself = false
}
