import AppKit
import Carbon.HIToolbox

/// Where the cursor is: the app in front, and which of its boxes, as far as the app says.
struct Place: @unchecked Sendable { // an AXUIElement may be used on every thread
    let app: pid_t
    /// What has the cursor: a box, or a page or list. Nil when the app doesn't say.
    var focus: AXUIElement?
    var isBox = false
    var isPassword = false
    /// Chrome, and apps made with it such as Claude and Slack. They don't correct what is typed.
    var isWeb = false
    var editable = Material.Editable.unknown
    /// The label of the box and the address of its page. Some apps have one box for all chats, and only these change.
    var label = ""

    enum Landing: Equatable {
        case type
        /// Typed, and left on the clipboard too: the app doesn't say that there is a box that takes it.
        case typeAndKeep
        /// Not typed: the cursor is somewhere else by now.
        case copy
        /// Not typed either: macOS keeps us out of this app.
        case notAllowed

        /// An app that told about its box has let us in.
        func when(allowed: Bool) -> Landing { self == .typeAndKeep && !allowed ? .notAllowed : self }
    }

    /// What may be done with words that started in `self`, when the cursor is in `now`.
    func landing(now: Place) -> Landing {
        guard now.app == app, !isPassword, !now.isPassword else { return .copy }
        if isBox {
            guard now.isBox, let focus, let other = now.focus, CFEqual(focus, other), label == now.label else { return .copy }
        } else if focus != nil, now.isBox { return .copy } // it started outside any box, and this one was picked later
        return now.isBox && now.editable == .yes ? .type : .typeAndKeep
    }

    /// Asked last, right before a key is pressed. macOS tells at once when a password box has the cursor.
    @MainActor static func isOpen(_ app: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app && !IsSecureEventInputEnabled()
    }
}
