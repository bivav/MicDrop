import AppKit
import Carbon.HIToolbox

/// Reserves single keys with macOS, which needs no permission. No other app gets them, and no other key is seen.
@MainActor
final class HotKeys {
    enum Name: UInt32, CaseIterable { case talk = 1, esc, clipboard, enter, keypad }

    var onPress: ((Name, _ down: Bool, _ at: TimeInterval) -> Void)?
    private var held: [Name: (shortcut: Shortcut, key: EventHotKeyRef)] = [:]
    private var handler: EventHandlerRef?
    fileprivate static weak var current: HotKeys?

    func has(_ name: Name) -> Bool { held[name] != nil }

    /// Reserves these, and gives all others back.
    func reserve(_ wanted: [Name: Shortcut]) {
        for (name, old) in held where wanted[name] != old.shortcut {
            UnregisterEventHotKey(old.key)
            held[name] = nil
        }
        if !wanted.isEmpty { listen() }
        for (name, shortcut) in wanted where held[name] == nil {
            var key: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(Typer.mark), id: name.rawValue)
            guard RegisterEventHotKey(UInt32(shortcut.key), shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &key) == noErr, let key else { continue }
            held[name] = (shortcut, key)
        }
    }

    private func listen() {
        guard handler == nil else { return }
        Self.current = self
        var kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, let name = Name(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed), at = GetEventTime(event)
            MainActor.assumeIsolated { HotKeys.current?.onPress?(name, down, at) }
            return noErr
        }, kinds.count, &kinds, nil, &handler)
    }
}

extension Shortcut {
    var carbonModifiers: UInt32 {
        let flags = CGEventFlags(rawValue: modifiers)
        return [(CGEventFlags.maskCommand, cmdKey), (.maskShift, shiftKey), (.maskAlternate, optionKey), (.maskControl, controlKey)]
            .reduce(0) { flags.contains($1.0) ? $0 | UInt32($1.1) : $0 }
    }
}
