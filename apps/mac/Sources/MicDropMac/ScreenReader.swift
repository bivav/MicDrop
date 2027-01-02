import AppKit
import Carbon.HIToolbox

/// Asks the app in front about its box with the cursor. An app that hangs answers late, so nothing is asked on the main
/// thread: every key press on the Mac goes through that one (`KeyWatcher`).
///
/// Text is only read after someone said "mic drop", except for the one letter before the cursor, and as many letters before it
/// as MicDrop itself has just written there: whether they are still its own (`holds`). All else is in what kind of box the
/// cursor is, and whether it is still the same one.
@MainActor
struct ScreenReader {
    let typer: Typer

    /// The text an order is about, in the place where it was said.
    func read(_ place: Place) async -> Material {
        let now = await Self.place(in: place.app, patient: place.focus != nil), isThere = place.landing(now: now) != .copy
        if place.isPassword || !place.isBox && (now.isPassword || IsSecureEventInputEnabled()) {
            return Material(refusal: MacText.Order.passwordBox)
        }
        let from = place.isBox ? place : isThere ? now : Place(app: place.app)
        if let focus = from.focus {
            let said = await Self.ask(from.app) { (picked: Self.string(kAXSelectedTextAttribute, of: focus), length: Self.selectedLength(of: focus)) }
            if let picked = said.picked, !picked.isBlank { return Material(kind: .selection, text: picked, editable: from.editable) }
            if from.editable == .yes, said.length == 0 { return await box(from) }
        }
        // The app doesn't say what is selected: ask it to copy that.
        if isThere, Place.isOpen(place.app), let picked = await typer.copySelection(), !picked.isBlank {
            return Material(kind: .selection, text: picked, editable: from.editable)
        }
        return from.editable == .yes ? await box(from) : Material(editable: from.editable)
    }

    private func box(_ place: Place) async -> Material {
        guard let focus = place.focus else { return Material(editable: .yes) }
        let text = await Self.ask(place.app) { Self.boxText(of: focus) }
        return text.isBlank ? Material(editable: .yes) : Material(kind: .box, text: text, editable: .yes)
    }

    /// Makes everything in the box selected, ready to be replaced. False when that isn't the text we read: it changed
    /// meanwhile, or ⌘A took more than the box.
    func selectBox(_ place: Place, holding text: String) async -> Bool {
        let now = await Self.place(in: place.app)
        guard place.landing(now: now) != .copy, let focus = now.focus,
              await Self.ask(place.app, { Self.boxText(of: focus) }).squeezed == text.squeezed,
              Place.isOpen(place.app), Typer.press("a") else { return false }
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(50))
            if await Self.ask(place.app, { Self.string(kAXSelectedTextAttribute, of: focus) })?.squeezed == text.squeezed { return true }
        }
        return false
    }

    /// False when something else is selected by now. True when the app doesn't say.
    func stillSelected(_ place: Place, _ text: String) async -> Bool {
        let now = await Self.place(in: place.app)
        guard place.landing(now: now) != .copy else { return false }
        guard let focus = now.focus, let selected = await Self.ask(place.app, { Self.string(kAXSelectedTextAttribute, of: focus) }), !selected.isEmpty else { return true }
        return selected.squeezed == text.squeezed
    }

    // MARK: What the app in front tells about itself

    /// Where the cursor is in this app. Apps made with web technology only answer after they are asked to, and some never do,
    /// so it takes up to a second. Not `patient`: it is asked once.
    static func place(in app: pid_t, patient: Bool = true) async -> Place {
        let end = Date().addingTimeInterval(patient ? 1 : 0)
        var asked = false
        while true {
            let wake = asked
            if let found = await ask(app, { look(in: app, wake: wake) }) { return found }
            guard Date() < end else { return Place(app: app) }
            if asked { try? await Task.sleep(for: .milliseconds(80)) }
            asked = true
        }
    }

    /// What can be done with words for `place` now, and whether a space has to go first.
    static func landing(for place: Place) async -> (Place.Landing, needsSpace: Bool) {
        let now = await Self.place(in: place.app, patient: place.focus != nil), landing = place.landing(now: now)
        guard landing != .copy, let focus = now.focus else { return (landing, false) }
        return (landing, await ask(place.app) { letterBefore(focus).map(Typer.spaceNeeded) ?? false })
    }

    /// Whether `text`, which MicDrop wrote, still stands right before the cursor, with nothing selected. Then nobody changed it,
    /// and it can be written anew. Gives the box as it is now, as writing in it may have changed its label. Nil also when the
    /// app doesn't say. `patient`: the app may not have put it in yet.
    static func holds(_ text: String, in place: Place, patient: Bool = true) async -> Place? {
        let length = text.utf16.count
        for turn in 0..<(patient ? 9 : 1) {
            if turn > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            let now = await glance(at: place.app, wakes: false)
            guard let focus = now.focus else { continue }
            guard let old = place.focus, CFEqual(old, focus), CursorTrack.counts(now), !text.isEmpty || now.label == place.label else { return nil }
            if await ask(place.app, { before(focus, length)?.evenly == text.evenly }) { return now }
        }
        return nil
    }

    /// The cursor in this box, or what is selected there. Nil when another one has the cursor.
    static func cursor(in place: Place) async -> CFRange? {
        let now = await glance(at: place.app, wakes: false)
        guard let old = place.focus, let focus = now.focus, CFEqual(old, focus), CursorTrack.counts(now) else { return nil }
        return await ask(place.app) { selection(of: focus) }
    }

    /// Whether `text` stands at this place in the box. `patient`: the app may not have put it in yet.
    static func holds(_ text: String, at start: Int, in place: Place, patient: Bool = true) async -> Bool {
        guard let focus = place.focus, !text.isEmpty else { return false }
        for turn in 0..<(patient ? 9 : 1) {
            if turn > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            if await ask(place.app, { Self.text(of: focus, CFRange(location: start, length: text.utf16.count))?.evenly == text.evenly }) { return true }
        }
        return false
    }

    /// Selects `text`, which stands at this place, so that the next words take its place. Without a text the cursor goes there.
    /// When the app didn't do it, all is as it was.
    static func select(_ text: String, at start: Int, in place: Place) async -> Bool {
        guard let focus = place.focus else { return false }
        let range = CFRange(location: start, length: text.utf16.count)
        guard let old = await ask(place.app, { () -> CFRange? in
            guard text.isEmpty || Self.text(of: focus, range)?.evenly == text.evenly, let old = selection(of: focus) else { return nil }
            return select(range, of: focus) ? old : nil
        }) else { return false }
        for _ in 0..<10 {
            if await ask(place.app, {
                let now = selection(of: focus)
                return now?.location == range.location && now?.length == range.length && (text.isEmpty || string(kAXSelectedTextAttribute, of: focus)?.evenly == text.evenly)
            }) { return true }
            try? await Task.sleep(for: .milliseconds(40))
        }
        await select(old, in: place)
        return false
    }

    static func select(_ range: CFRange, in place: Place) async {
        guard let focus = place.focus else { return }
        _ = await ask(place.app) { select(range, of: focus) }
    }

    /// The same, asked once. `wakes`: an app that says nothing is asked to answer from now on, and the next look gets it.
    static func glance(at app: pid_t, wakes: Bool) async -> Place {
        await ask(app) { look(in: app, wake: false) ?? (wakes ? look(in: app, wake: true) : nil) } ?? Place(app: app)
    }

    /// Whether this point is in the box, or this close to it. An app that doesn't say where its box is gets the benefit of the doubt.
    static func covers(_ focus: AXUIElement, _ point: CGPoint, in app: pid_t, edge: CGFloat = 0) async -> Bool {
        await ask(app) {
            var corner = CGPoint.zero, size = CGSize.zero
            guard let place = attribute(kAXPositionAttribute, of: focus), CFGetTypeID(place) == AXValueGetTypeID(), AXValueGetValue(place as! AXValue, .cgPoint, &corner),
                  let area = attribute(kAXSizeAttribute, of: focus), CFGetTypeID(area) == AXValueGetTypeID(), AXValueGetValue(area as! AXValue, .cgSize, &size) else { return true }
            return CGRect(origin: corner, size: size).insetBy(dx: -edge, dy: -edge).contains(point)
        }
    }

    /// One line for every app, so nobody waits for one that hangs.
    private final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [pid_t: DispatchQueue] = [:]
        subscript(app: pid_t) -> DispatchQueue {
            lock.withLock {
                if let line = all[app] { return line }
                let line = DispatchQueue(label: "micdrop.screen.\(app)", qos: .userInitiated)
                all[app] = line
                return line
            }
        }
    }
    private nonisolated static let lines = Lines()

    /// Our own window, in a self-test, only answers on the main thread.
    private nonisolated static func ask<Answer>(_ app: pid_t, _ question: @escaping () -> Answer) async -> Answer {
        if app == ProcessInfo.processInfo.processIdentifier { return await MainActor.run { question() } }
        return await withCheckedContinuation { done in lines[app].async { done.resume(returning: question()) } }
    }

    /// Chrome begins to answer two seconds after it is asked to, and counts from the start when it is asked again.
    final class Woken: @unchecked Sendable {
        static let pause: TimeInterval = 10
        private let lock = NSLock()
        private var last: [pid_t: Date] = [:]
        func isTime(for pid: pid_t, now: Date = Date()) -> Bool {
            lock.withLock {
                last = last.filter { now.timeIntervalSince($0.value) < Self.pause }
                guard last[pid] == nil else { return false }
                last[pid] = now
                return true
            }
        }
    }
    private nonisolated static let woken = Woken()

    private nonisolated static func look(in pid: pid_t, wake: Bool) -> Place? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        // Slack, Claude and the like know the first. Chrome only knows the second, and says that it doesn't
        if wake, AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .attributeUnsupported, woken.isTime(for: pid) {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        guard let value = attribute(kAXFocusedUIElementAttribute, of: app), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let focus = value as! AXUIElement
        AXUIElementSetMessagingTimeout(focus, 0.5)
        let role = role(focus)
        guard role != kAXWindowRole else { return nil }
        var place = Place(app: pid, focus: focus, isBox: [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role), editable: editable(focus, role))
        guard place.isBox else { return place }
        place.isPassword = string(kAXSubroleAttribute, of: focus) == kAXSecureTextFieldSubrole
        var names: CFArray?
        place.isWeb = AXUIElementCopyAttributeNames(focus, &names) == .success && (names as? [String])?.contains("ChromeAXNodeId") == true
        place.label = label(of: focus)
        return place
    }

    /// "Message to Sam", and the address of the page without what comes after ? and #, which changes when a draft is saved.
    private nonisolated static func label(of box: AXUIElement) -> String {
        let hint = string(kAXPlaceholderValueAttribute, of: box)
        let names = [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { string($0, of: box) }.filter { $0 != hint }
        var page = "", element = box
        for _ in 0..<60 {
            guard let value = attribute(kAXParentAttribute, of: element), CFGetTypeID(value) == AXUIElementGetTypeID() else { break }
            element = value as! AXUIElement
            let role = role(element)
            if role == "AXWebArea", let url = attribute(kAXURLAttribute, of: element) as? URL { page = (url.host ?? "") + url.path }
            if role == "AXWebArea" || role == kAXWindowRole { break }
        }
        return (names + [page]).joined(separator: "\n")
    }

    private nonisolated static func role(_ element: AXUIElement) -> String { string(kAXRoleAttribute, of: element) ?? "" }

    /// A box to write in, and not only one to read from, like the text of a Terminal window.
    private nonisolated static func editable(_ element: AXUIElement, _ role: String) -> Material.Editable {
        if role == "AXWebArea" || role == kAXStaticTextRole { return .no }
        guard [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) else { return .unknown }
        return isSettable(kAXValueAttribute, of: element).map { $0 ? .yes : .no } ?? .unknown
    }

    private nonisolated static func isSettable(_ name: String, of element: AXUIElement) -> Bool? {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success ? settable.boolValue : nil
    }

    /// Without the grey hint that some apps give as the text of an empty box.
    private nonisolated static func boxText(of element: AXUIElement) -> String {
        let text = string(kAXValueAttribute, of: element) ?? ""
        return text == string(kAXPlaceholderValueAttribute, of: element) ? "" : text
    }

    private nonisolated static func selection(of element: AXUIElement) -> CFRange? {
        guard let value = attribute(kAXSelectedTextRangeAttribute, of: element), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
    }

    private nonisolated static func selectedLength(of element: AXUIElement) -> Int? { selection(of: element)?.length }

    private nonisolated static func select(_ range: CFRange, of element: AXUIElement) -> Bool {
        var range = range
        guard let value = AXValueCreate(.cfRange, &range) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    /// The letter before the cursor. Many apps don't say.
    private nonisolated static func letterBefore(_ box: AXUIElement) -> Character? {
        guard let range = selection(of: box), range.location > 0 else { return nil }
        return text(of: box, CFRange(location: range.location - 1, length: 1))?.last
    }

    /// So many letters before the cursor. Nil when there are fewer, when something is selected, or when the app doesn't say.
    private nonisolated static func before(_ box: AXUIElement, _ length: Int) -> String? {
        guard let range = selection(of: box), range.length == 0, range.location >= length else { return nil }
        guard length > 0 else { return range.location == 0 || text(of: box, CFRange(location: range.location - 1, length: 1)) != nil ? "" : nil }
        return text(of: box, CFRange(location: range.location - length, length: length))
    }

    private nonisolated static func text(of box: AXUIElement, _ range: CFRange) -> String? {
        var range = range, result: CFTypeRef?
        guard let wanted = AXValueCreate(.cfRange, &range),
              AXUIElementCopyParameterizedAttributeValue(box, kAXStringForRangeParameterizedAttribute as CFString, wanted, &result) == .success else { return nil }
        return result as? String
    }

    nonisolated static func string(_ name: String, of element: AXUIElement) -> String? { attribute(name, of: element) as? String }

    nonisolated static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    #if DEBUG || MICDROP_TESTING
    /// For ./selftest.sh look: what each open app says about its box. Kinds and lengths only, never the text.
    static func describe() async -> String {
        var lines: [String] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let pid = app.processIdentifier, name = app.localizedName ?? "?", start = Date()
            let first = await place(in: pid)
            guard let focus = first.focus else { lines.append("\(name): says nothing"); continue }
            let woke = Date().timeIntervalSince(start), again = Date()
            let second = await place(in: pid)
            let took = Date().timeIntervalSince(again)
            try? await Task.sleep(for: .milliseconds(700))
            let third = await place(in: pid)
            let more = await ask(pid) {
                "\(role(focus)), text \(string(kAXValueAttribute, of: focus)?.count ?? -1), box \(boxText(of: focus).count), selected \(string(kAXSelectedTextAttribute, of: focus)?.count ?? -1) / \(selectedLength(of: focus) ?? -1), letter before the cursor \(selection(of: focus)?.location == 0 ? "none" : letterBefore(focus) == nil ? "not told" : "told"), writes along \(before(focus, 0) != nil) \(isSettable(kAXSelectedTextRangeAttribute, of: focus) ?? false)"
            }
            lines.append("\(name): \(more), editable \(first.editable), live \(!first.isBox ? "show" : first.isWeb ? "keys" : "paste"), "
                + String(format: "found after %.0f ms, then in %.0f ms, ", woke * 1000, took * 1000)
                + "same later \(second.landing(now: third) != .copy), label \(second.label.count)")
        }
        return lines.joined(separator: "\n")
    }
    #endif
}

extension String {
    var isBlank: Bool { !unicodeScalars.contains { !CharacterSet.whitespacesAndNewlines.contains($0) && !["\u{200B}", "\u{FEFF}", "\u{FFFC}"].contains($0) } }
    /// Letter by letter, with every kind of space the same: web pages write some of them in another way.
    var evenly: String { String(map { $0.isWhitespace ? " " : $0 }) }
    /// Apps give line breaks and spaces in their own ways, so texts are compared without them.
    var squeezed: String { String(unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && !["\u{200B}", "\u{FEFF}", "\u{FFFC}"].contains($0) }) }
}
