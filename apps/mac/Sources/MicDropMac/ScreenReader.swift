import AppKit
import Carbon.HIToolbox

/// Asks the app in front about its box with the cursor. An app that hangs answers late, so nothing is asked on the main
/// thread: every key press on the Mac goes through that one (`KeyWatcher`).
///
/// Text is only read after someone said "mic drop", except for the one letter before the cursor. All else is in what kind
/// of box the cursor is, and whether it is still the same one.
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
            if from.isBox, from.editable != .no, said.length == 0 { return await box(from) }
        }
        // The app doesn't say what is selected: ask it to copy that.
        if isThere, Place.isOpen(place.app), let picked = await typer.copySelection(), !picked.isBlank {
            return Material(kind: .selection, text: picked, editable: from.editable)
        }
        return from.isBox && from.editable != .no ? await box(from) : Material(editable: from.editable)
    }

    private func box(_ place: Place) async -> Material {
        guard let focus = place.focus else { return Material(editable: place.editable) }
        let (text, cursor) = await Self.ask(place.app) { (Self.boxText(of: focus), Self.selection(of: focus)?.location) }
        return text.isBlank ? Material(editable: place.editable) : Material(kind: .box, text: text, editable: place.editable, cursor: cursor)
    }

    /// For an app that doesn't say what is in its box, such as Google Docs: ⌘A and ⌘C, as the user would. All of it stays selected.
    /// Only after an order that can't be done without a text. Nil when the app says that the box is empty, or when no box has the cursor.
    func readByKeys(_ place: Place) async -> Material? {
        let now = await Self.place(in: place.app)
        guard place.landing(now: now) != .copy, !now.isPassword, now.focus == nil || now.isBox && now.editable != .no, Access.isAllowed(in: place.app) else { return nil }
        if let focus = now.focus, await Self.ask(place.app, { Self.string(kAXValueAttribute, of: focus) }) == "" { return nil }
        guard Place.isOpen(place.app), Typer.press("a") else { return nil }
        try? await Task.sleep(for: .milliseconds(120))
        guard Place.isOpen(place.app), let text = await typer.copySelection(), !text.isBlank else { return nil }
        return Material(kind: .selection, text: text, editable: now.editable)
    }

    /// Makes everything in the box selected, ready to be replaced. False when that isn't the text we read: it changed
    /// meanwhile, or ⌘A took more than the box.
    func selectBox(_ place: Place, holding text: String) async -> Bool {
        let now = await Self.place(in: place.app)
        guard place.landing(now: now) != .copy, let focus = now.focus,
              await Self.ask(place.app, { Self.boxText(of: focus) }).isSame(as: text),
              Place.isOpen(place.app), Typer.press("a") else { return false }
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(50))
            if await Self.ask(place.app, { Self.string(kAXSelectedTextAttribute, of: focus) })?.isSame(as: text) == true { return true }
        }
        // Some apps never say what is selected: look at what ⌘C takes
        guard Place.isOpen(place.app), let picked = await typer.copySelection() else { return false }
        return picked.isSame(as: text)
    }

    /// False when something else is selected by now. True when the app doesn't say.
    func stillSelected(_ place: Place, _ text: String) async -> Bool {
        let now = await Self.place(in: place.app)
        guard place.landing(now: now) != .copy else { return false }
        guard let focus = now.focus, let selected = await Self.ask(place.app, { Self.string(kAXSelectedTextAttribute, of: focus) }), !selected.isEmpty else { return true }
        return selected.isSame(as: text)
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

    private nonisolated static let line = DispatchQueue(label: "micdrop.screen", qos: .userInitiated)

    /// Our own window, in a self-test, only answers on the main thread.
    private nonisolated static func ask<Answer>(_ app: pid_t, _ question: @escaping () -> Answer) async -> Answer {
        if app == ProcessInfo.processInfo.processIdentifier { return await MainActor.run { question() } }
        return await withCheckedContinuation { done in line.async { done.resume(returning: question()) } }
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
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success else { return .unknown }
        return settable.boolValue ? .yes : .no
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

    /// The letter before the cursor. Many apps don't say.
    private nonisolated static func letterBefore(_ box: AXUIElement) -> Character? {
        guard let range = selection(of: box), range.location > 0 else { return nil }
        var before = CFRange(location: range.location - 1, length: 1), result: CFTypeRef?
        guard let wanted = AXValueCreate(.cfRange, &before),
              AXUIElementCopyParameterizedAttributeValue(box, kAXStringForRangeParameterizedAttribute as CFString, wanted, &result) == .success else { return nil }
        return (result as? String)?.last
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
                "\(role(focus)), text \(string(kAXValueAttribute, of: focus)?.count ?? -1), box \(boxText(of: focus).count), selected \(string(kAXSelectedTextAttribute, of: focus)?.count ?? -1) / \(selectedLength(of: focus) ?? -1)"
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
    /// Apps give line breaks and spaces in their own ways, so texts are compared without them.
    func isSame(as other: String) -> Bool {
        if squeezed == other.squeezed { return true }
        // A bullet, a mention or an emoji can be a picture in one of them
        let letters = [self, other].map { $0.filter { $0.isLetter || $0.isNumber } }
        return !letters[0].isEmpty && letters[0] == letters[1]
    }
    var squeezed: String { String(unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && !["\u{200B}", "\u{FEFF}", "\u{FFFC}"].contains($0) }) }
}
