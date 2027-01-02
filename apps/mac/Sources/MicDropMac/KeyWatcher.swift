import AppKit
import Carbon.HIToolbox

/// Takes the shortcut (and Esc and Return, only while listening) before any other app gets it. Every other key passes untouched:
/// nothing typed is read, kept or logged. Allowed for some apps only, it is shown no keys, and reserves its own (`HotKeys`).
@MainActor
final class KeyWatcher {
    nonisolated static let escKey: Int64 = 53
    /// Return, and Enter on the number pad.
    nonisolated static let returnKeys: [HotKeys.Name: Int64] = [.enter: 36, .keypad: 76]
    /// ⌥ alone could still become ⌥ with a letter. After this long it is the shortcut.
    static let aloneTime: TimeInterval = 0.15
    fileprivate static weak var current: KeyWatcher?

    var shortcut = Shortcut.end { didSet { if shortcut != oldValue { waiting = nil; isOurs = false; reserve() } } }
    private(set) var machine = PressMachine() { didSet { if machine.isListening != oldValue.isListening { reserve() } } }
    private(set) var access: Access
    var isPasswordBox: () -> Bool = { IsSecureEventInputEnabled() }
    var onAction: ((PressMachine.Action) -> Void)?
    /// Set while a new shortcut is being picked: it gets every key, and no app does.
    var onPick: ((Shortcut.Pick) -> Void)? { didSet { lone = nil; reserve() } }
    /// ⌃⌘V opens the clipboard. Nil while it is off: then the key belongs to the app in front.
    var onClipboard: (() -> Void)? { didSet { reserve() } }
    /// Set while it listens by itself and somebody talks: then Esc drops that. Otherwise Esc belongs to the app in front.
    var onEsc: (() -> Void)? { didSet { if (onEsc == nil) != (oldValue == nil) { reserve() } } }
    /// Return ends the talking while this is set. True: some words aren't in the box yet, so no app gets it, and `pressReturn` follows.
    var onReturn: (() -> Bool)? { didSet { if (onReturn == nil) != (oldValue == nil) { reserve() } } }
    /// A test presses nothing.
    var pressesReturn: () -> Void = { Typer.pressReturn() }
    /// When somebody last typed something. Which key it was is not kept.
    private(set) var typedAt: TimeInterval = 0
    private let hotKeys = HotKeys()
    /// Nothing is reserved before `start`, so not in a test either.
    private var started = false
    private var tap: CFMachPort?
    private var isOurs = false
    private var escIsOurs = false
    private var waiting: TimeInterval?     // since when a lone ⌥ is down
    private var since: TimeInterval = 0    // when the lone ⌥ that is ours went down
    private var lone: Int64?               // the modifier pressed while picking, until another key joins it
    private var swallowed: Set<Int64> = [] // keys that were picked, until they are let go

    init(access: Access = .none) {
        self.access = access
        hotKeys.onPress = { [weak self] in self?.pressed($0, down: $1, at: $2) }
    }

    var isRunning: Bool {
        access == .someApps ? hotKeys.has(.talk) || onPick != nil : tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
    }

    /// ⌥, ⌘ or ⌃ alone can't be reserved: that takes seeing every key.
    func canUse(_ shortcut: Shortcut) -> Bool { access != .someApps || !shortcut.isModifier }

    /// False until macOS allows it. Safe to call again, also when that has changed.
    @discardableResult
    func start(_ now: Access = .now) -> Bool {
        started = true
        if now != access {
            access = now
            waiting = nil; isOurs = false; escIsOurs = false; swallowed = []
            if let tap { CFMachPortInvalidate(tap) }
            tap = nil
        }
        hotKeys.reserve(wanted)
        guard access == .allApps else { return isRunning }
        if let tap {
            if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
            return isRunning
        }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged, .leftMouseDown].reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard AXIsProcessTrusted(),
              let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: keyCallback, userInfo: nil)
        else { return false }
        Self.current = self
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func cancel() { emit(machine.cancel()) }
    func abort() { _ = machine.cancel() }
    func timeUp() { emit(machine.timeUp()) }

    /// True when the key is ours and no app should see it.
    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .leftMouseDown: // ⌥ with a click is not the shortcut
            joined(at: Self.time(of: event))
            return false
        case .flagsChanged:
            modifier(event)
            return false // the apps need to know about ⌥ and ⌘
        case .keyDown, .keyUp: break
        default: return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == Typer.mark { return false } // our own
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let held = event.flags.intersection(Shortcut.allModifiers)

        if swallowed.contains(key) {
            if type == .keyUp { swallowed.remove(key); return true }
            if isRepeat { return true }
        }
        if let onPick {
            guard type == .keyDown else { return false }
            if !isRepeat {
                swallowed.insert(key)
                lone = nil
                let pick = picked(Shortcut.pick(key, event.flags, letter: NSEvent(cgEvent: event)?.characters(byApplyingModifiers: []) ?? ""))
                DispatchQueue.main.async { onPick(pick) }
            }
            return true
        }
        if type == .keyDown, !isRepeat { joined(at: Self.time(of: event)) }
        let isForTalking = key == shortcut.key && held.rawValue == shortcut.modifiers
        if let onClipboard, type == .keyDown, !isRepeat, held == [.maskControl, .maskCommand], !isForTalking, !machine.isListening,
           KeyLayout.key(for: "v").map(Int64.init) == key {
            swallowed.insert(key)
            DispatchQueue.main.async { onClipboard() }
            return true
        }

        if key == shortcut.key {
            if type == .keyUp {
                guard isOurs else { return false }
                isOurs = false
                emit(machine.up(at: Self.time(of: event)))
                return true
            }
            if isRepeat { return isOurs }
            guard held.rawValue == shortcut.modifiers else { return false } // Shift+End and the like keep working
            isOurs = true
            emit(machine.down(at: Self.time(of: event)))
            return true
        }
        if type == .keyDown, BoxWatcher.isTyping(event) { typedAt = ProcessInfo.processInfo.systemUptime }
        if type == .keyDown, !isRepeat, held.isEmpty, Self.returnKeys.values.contains(key), machine.isListening, let onReturn {
            let waits = onReturn()
            if waits { swallowed.insert(key) }
            emit(machine.timeUp())
            return waits
        }
        guard key == Self.escKey else { return false }
        if type == .keyUp {
            defer { escIsOurs = false }
            return escIsOurs
        }
        if isRepeat { return escIsOurs }
        guard held.isEmpty || isOurs, machine.isListening || onEsc != nil else { return false } // held, the shortcut may be ⌥ itself
        escIsOurs = true
        if machine.isListening { emit(machine.cancel()) } else if let onEsc { DispatchQueue.main.async { onEsc() } }
        return true
    }

    // MARK: Allowed for some apps only

    /// The keys to reserve now. None while one is picked, or the card would not get it.
    var wanted: [HotKeys.Name: Shortcut] {
        guard access == .someApps, onPick == nil else { return [:] }
        var keys: [HotKeys.Name: Shortcut] = [:]
        if canUse(shortcut) { keys[.talk] = shortcut }
        if machine.isListening || onEsc != nil { keys[.esc] = Shortcut(key: Self.escKey) }
        if machine.isListening, onReturn != nil { for (name, key) in Self.returnKeys { keys[name] = Shortcut(key: key) } }
        if !machine.isListening, onClipboard != nil, let v = KeyLayout.key(for: "v") {
            let both = CGEventFlags([.maskControl, .maskCommand]).rawValue
            if shortcut.key != Int64(v) || shortcut.modifiers != both { keys[.clipboard] = Shortcut(key: Int64(v), modifiers: both) }
        }
        return keys
    }

    /// Later: a key is not given back in the middle of its own press.
    private func reserve() {
        guard started else { return }
        DispatchQueue.main.async { self.hotKeys.reserve(self.wanted) }
    }

    func pressed(_ name: HotKeys.Name, down: Bool, at time: TimeInterval) {
        switch name {
        case .talk where down:
            guard machine.isListening || !isPasswordBox() else { return }
            isOurs = true
            emit(machine.down(at: time))
        case .talk:
            guard isOurs else { return }
            isOurs = false
            emit(machine.up(at: time))
        case .esc: if down { if machine.isListening { emit(machine.cancel()) } else { onEsc?() } }
        case .enter, .keypad: if down { enter() }
        case .clipboard: if down, !machine.isListening { onClipboard?() }
        }
    }

    /// A Return that no app got, as it was reserved or whistled. False when it doesn't end any talking.
    @discardableResult func enter() -> Bool {
        guard machine.isListening, let onReturn else { return false }
        let waits = onReturn()
        emit(machine.timeUp())
        if !waits { DispatchQueue.main.async { self.pressReturn() } }
        return true
    }

    /// Return, for the box with the cursor. While it is reserved it would come back to us, so for a moment it isn't.
    func pressReturn() {
        if hotKeys.has(.enter) {
            hotKeys.reserve(wanted.filter { Self.returnKeys[$0.key] == nil })
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.reserve() }
        }
        pressesReturn()
    }

    /// What can't be reserved is refused, and the card says why.
    private func picked(_ pick: Shortcut.Pick) -> Shortcut.Pick {
        if case .yes(let shortcut) = pick, !canUse(shortcut) { return .no(MacText.Settings.needsAllApps) }
        return pick
    }

    // MARK: ⌥, ⌘ or ⌃ by itself

    private func modifier(_ event: CGEvent) {
        let key = event.getIntegerValueField(.keyboardEventKeycode), held = event.flags.intersection(Shortcut.allModifiers)
        let count = [CGEventFlags.maskCommand, .maskShift, .maskControl, .maskAlternate].filter(held.contains).count
        if let onPick {
            if count == 1, lone == nil, Shortcut.isDown(key, event.flags) != false { lone = key }
            else if count > 1 { lone = nil }
            else if count == 0, let picked = lone, picked == key {
                lone = nil
                let pick = self.picked(Shortcut.pick(key, []))
                DispatchQueue.main.async { onPick(pick) }
            }
            return
        }
        guard shortcut.isModifier else { return }
        let now = Self.time(of: event)
        guard key == shortcut.key, let down = Shortcut.isDown(key, event.flags) else { joined(at: now); return }
        if down {
            guard count == 1 else { return }
            waiting = now
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.aloneTime) { [weak self] in
                guard let self, self.waiting == now else { return }
                self.waiting = nil
                self.isOurs = true
                self.since = now
                self.emit(self.machine.down(at: now))
            }
        } else if let since = waiting {
            waiting = nil
            emit(machine.down(at: since))
            emit(machine.up(at: now))
        } else if isOurs {
            isOurs = false
            emit(machine.up(at: now))
        }
    }

    /// Another key or a click came with the lone modifier, so it was meant for the app in front. Unless it has been down
    /// longer than a tap: then the user is talking, and what was said is kept.
    private func joined(at now: TimeInterval) {
        guard shortcut.isModifier else { return }
        waiting = nil
        guard isOurs, now - since < PressMachine.holdTime else { return }
        isOurs = false
        emit(machine.cancel())
    }

    /// When the key moved, not when we got to it: a busy moment must not turn a tap into a hold.
    private static func time(of event: CGEvent) -> TimeInterval {
        let t = NSEvent(cgEvent: event)?.timestamp ?? 0
        return t > 0 ? t : ProcessInfo.processInfo.systemUptime
    }

    /// Later, so the key press itself is never kept waiting.
    private func emit(_ action: PressMachine.Action) {
        guard action != .none else { return }
        DispatchQueue.main.async { self.onAction?(action) }
    }
}

private func keyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                         refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    let ours = MainActor.assumeIsolated { KeyWatcher.current?.handle(type, event) ?? false }
    return ours ? nil : Unmanaged.passUnretained(event)
}
