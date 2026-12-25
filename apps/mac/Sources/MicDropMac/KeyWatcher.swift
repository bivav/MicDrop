import AppKit

/// Takes the shortcut (and Esc, only while listening) before any other app gets it. Every other key passes untouched:
/// nothing typed is read, kept or logged.
@MainActor
final class KeyWatcher {
    static let escKey: Int64 = 53
    /// ⌥ alone could still become ⌥ with a letter. After this long it is the shortcut.
    static let aloneTime: TimeInterval = 0.15
    fileprivate static weak var current: KeyWatcher?

    var shortcut = Shortcut.end { didSet { if shortcut != oldValue { waiting = nil; isOurs = false } } }
    private(set) var machine = PressMachine()
    var onAction: ((PressMachine.Action) -> Void)?
    /// Set while a new shortcut is being picked: it gets every key, and no app does.
    var onPick: ((Shortcut.Pick) -> Void)? { didSet { lone = nil } }
    /// ⌃⌘V opens the clipboard. Nil while it is off: then the key belongs to the app in front.
    var onClipboard: (() -> Void)?
    private var tap: CFMachPort?
    private var isOurs = false
    private var escIsOurs = false
    private var waiting: TimeInterval?     // since when a lone ⌥ is down
    private var lone: Int64?               // the modifier pressed while picking, until another key joins it
    private var swallowed: Set<Int64> = [] // keys that were picked, until they are let go

    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// False until Accessibility is allowed. Safe to call again.
    @discardableResult
    func start() -> Bool {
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
            joined()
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
                let pick = Shortcut.pick(key, event.flags, letter: NSEvent(cgEvent: event)?.characters(byApplyingModifiers: []) ?? "")
                DispatchQueue.main.async { onPick(pick) }
            }
            return true
        }
        if type == .keyDown, !isRepeat { joined() }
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
        guard key == Self.escKey else { return false }
        if type == .keyUp {
            defer { escIsOurs = false }
            return escIsOurs
        }
        if isRepeat { return escIsOurs }
        guard held.isEmpty, machine.isListening else { return false }
        escIsOurs = true
        emit(machine.cancel())
        return true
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
                DispatchQueue.main.async { onPick(Shortcut.pick(key, [])) }
            }
            return
        }
        guard shortcut.isModifier else { return }
        guard key == shortcut.key, let down = Shortcut.isDown(key, event.flags) else { joined(); return }
        let now = Self.time(of: event)
        if down {
            guard count == 1 else { return }
            waiting = now
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.aloneTime) { [weak self] in
                guard let self, self.waiting == now else { return }
                self.waiting = nil
                self.isOurs = true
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

    /// Another key or a click came with the lone modifier, so it was meant for the app in front.
    private func joined() {
        guard shortcut.isModifier else { return }
        waiting = nil
        guard isOurs else { return }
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
