import AppKit

extension NSWindow {
    /// Every desktop, and over full-screen apps. It has to be this from the start: a window that joins full-screen apps later is not shown there.
    static let everywhere: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

    /// Whether macOS shows it where the user is now, for the self-test.
    var isReallyOnScreen: Bool {
        guard windowNumber > 0 else { return false } // it has no number until it is shown for the first time
        let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(windowNumber)) as? [[String: Any]]
        return info?.first?[kCGWindowIsOnscreen as String] as? Bool ?? false
    }
}

extension NSScreen {
    static var withPointer: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? main
    }
}
