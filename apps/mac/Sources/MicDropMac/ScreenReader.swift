import AppKit
import Carbon.HIToolbox

/// Finds the text an order is about. Text is only read after someone said "mic drop". Live words only ask in what kind of
/// box the cursor is.
@MainActor
struct ScreenReader {
    let typer: Typer

    func read(_ pid: pid_t) async -> Material {
        let inFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        let focus = await Self.focus(of: pid)
        if focus.map(Self.isPassword) ?? false || inFront && IsSecureEventInputEnabled() {
            return Material(refusal: MacText.Order.passwordBox)
        }
        let editable = focus.map(Self.editable) ?? .unknown
        if let focus {
            if let picked = Self.string(kAXSelectedTextAttribute, of: focus), !picked.isBlank {
                return Material(kind: .selection, text: picked, editable: editable)
            }
            if editable == .yes, Self.selectedLength(of: focus) == 0 { return Self.box(focus) }
        }
        // The app doesn't say what is selected: ask it to copy that.
        if inFront, let picked = await typer.copySelection(), !picked.isBlank {
            return Material(kind: .selection, text: picked, editable: editable)
        }
        if editable == .yes, let focus { return Self.box(focus) }
        return Material(editable: editable)
    }

    private static func box(_ focus: AXUIElement) -> Material {
        let text = boxText(of: focus)
        return text.isBlank ? Material(editable: .yes) : Material(kind: .box, text: text, editable: .yes)
    }

    /// Makes everything in the box selected, ready to be replaced. False when that isn't the text we read: it changed
    /// meanwhile, or ⌘A took more than the box.
    func selectBox(_ pid: pid_t, holding text: String) async -> Bool {
        guard let focus = await Self.focus(of: pid), Self.boxText(of: focus).squeezed == text.squeezed else { return false }
        Typer.press(0) // ⌘A
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(50))
            if Self.string(kAXSelectedTextAttribute, of: focus)?.squeezed == text.squeezed { return true }
        }
        return false
    }

    /// False when something else is selected by now. True when the app doesn't say.
    func stillSelected(_ pid: pid_t, _ text: String) async -> Bool {
        guard let focus = await Self.focus(of: pid), let now = Self.string(kAXSelectedTextAttribute, of: focus), !now.isEmpty else {
            return true
        }
        return now.squeezed == text.squeezed
    }

    // MARK: What the app in front tells about itself

    /// The box or page with the cursor. Apps made with web technology only answer after they are asked to.
    static func focus(of pid: pid_t) async -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        if let found = focused(app), role(found) != kAXWindowRole { return found }
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(80))
            if let found = focused(app), role(found) != kAXWindowRole { return found }
        }
        return nil
    }

    private static func focused(_ app: AXUIElement) -> AXUIElement? {
        guard let value = attribute(kAXFocusedUIElementAttribute, of: app), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.5)
        return element
    }

    static func role(_ element: AXUIElement) -> String { string(kAXRoleAttribute, of: element) ?? "" }

    static func isPassword(_ element: AXUIElement) -> Bool { string(kAXSubroleAttribute, of: element) == kAXSecureTextFieldSubrole }

    /// How live words can go into the box with the cursor.
    static func route(into pid: pid_t) async -> LiveTyping.Route {
        guard let focus = await focus(of: pid), !isPassword(focus), isBox(focus) else { return .show }
        return isWeb(focus) ? .keys : .paste
    }

    /// Whether the cursor is still in a box that takes keys. Asked before every word.
    static func takesKeys(_ pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let focus = focused(app) else { return false }
        return isBox(focus) && isWeb(focus) && !isPassword(focus)
    }

    private static func isBox(_ element: AXUIElement) -> Bool { [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role(element)) }

    /// Chrome, and apps made with it such as Claude and Slack. They don't correct what is typed.
    private static func isWeb(_ element: AXUIElement) -> Bool {
        var names: CFArray?
        return AXUIElementCopyAttributeNames(element, &names) == .success && (names as? [String])?.contains("ChromeAXNodeId") == true
    }

    /// A box to write in, and not only one to read from, like the text of a Terminal window.
    static func editable(_ element: AXUIElement) -> Material.Editable {
        let role = role(element)
        if role == "AXWebArea" || role == kAXStaticTextRole { return .no }
        guard [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) else { return .unknown }
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success else { return .unknown }
        return settable.boolValue ? .yes : .no
    }

    /// Without the grey hint that some apps give as the text of an empty box.
    static func boxText(of element: AXUIElement) -> String {
        let text = string(kAXValueAttribute, of: element) ?? ""
        return text == string(kAXPlaceholderValueAttribute, of: element) ? "" : text
    }

    static func selectedLength(of element: AXUIElement) -> Int? {
        guard let value = attribute(kAXSelectedTextRangeAttribute, of: element), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range.length : nil
    }

    static func string(_ name: String, of element: AXUIElement) -> String? { attribute(name, of: element) as? String }

    static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// For ./selftest.sh look: what each open app says about its box. Kinds and lengths only, never the text.
    static func describe() async -> String {
        var lines: [String] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let pid = app.processIdentifier
            let quick = focused(AXUIElementCreateApplication(pid)).map(role) ?? "nothing"
            let start = Date()
            guard let focus = await focus(of: pid) else { lines.append("\(app.localizedName ?? "?"): says nothing"); continue }
            let wait = Int(Date().timeIntervalSince(start) * 1000)
            lines.append("\(app.localizedName ?? "?"): \(quick) -> \(role(focus)) after \(wait) ms, editable \(editable(focus)), live \(!isBox(focus) ? "show" : isWeb(focus) ? "keys" : "paste"), text \(string(kAXValueAttribute, of: focus)?.count ?? -1)"
                + ", hint \(string(kAXPlaceholderValueAttribute, of: focus)?.count ?? -1), box \(boxText(of: focus).count), selected \(string(kAXSelectedTextAttribute, of: focus)?.count ?? -1) / \(selectedLength(of: focus) ?? -1)")
        }
        return lines.joined(separator: "\n")
    }
}

extension String {
    var isBlank: Bool { !unicodeScalars.contains { !CharacterSet.whitespacesAndNewlines.contains($0) && !["\u{200B}", "\u{FEFF}", "\u{FFFC}"].contains($0) } }
    /// Apps give line breaks and spaces in their own ways, so texts are compared without them.
    var squeezed: String { String(unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && !["\u{200B}", "\u{FEFF}", "\u{FFFC}"].contains($0) }) }
}
