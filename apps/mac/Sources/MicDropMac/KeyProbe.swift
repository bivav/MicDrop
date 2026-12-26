#if DEBUG || MICDROP_TESTING
import AppKit
import Carbon.HIToolbox

/// ./selftest.sh keys: what macOS lets MicDrop do. Since 27.3 an app can be allowed for some apps only. Presses only F15,
/// which types nothing, while its own small window is in front, and F8 and End in the separate Chrome. Only those are counted.
final class KeyProbe: NSObject, NSApplicationDelegate {
    private let report: URL
    nonisolated(unsafe) static var seen = 0
    nonisolated(unsafe) static var reserved = 0
    private var arrived = 0

    init?(_ env: [String: String] = ProcessInfo.processInfo.environment) {
        guard let path = env["MICDROP_KEYS"] else { return nil }
        report = URL(fileURLWithPath: path)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            var lines = ["trusted \(AXIsProcessTrusted()), listen \(CGPreflightListenEventAccess()), post \(CGPreflightPostEventAccess())"]
            func may(_ name: String) -> Bool { NSRunningApplication.runningApplications(withBundleIdentifier: name).contains { Access.isAllowed(in: $0.processIdentifier) } }
            lines.append("access \(Access.now), may type in Notes, if open: \(may("com.apple.Notes")), Chrome: \(may("com.google.Chrome"))")
            let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                         callback: { _, _, event, _ in
                if event.getIntegerValueField(.keyboardEventKeycode) == 113 || event.getIntegerValueField(.keyboardEventKeycode) == 100 { KeyProbe.seen += 1 }
                return Unmanaged.passUnretained(event)
            }, userInfo: nil)
            lines.append("key tap made: \(port != nil)")
            if let port { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes) }
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 113 { self?.arrived += 1; return nil }
                return event
            }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "MicDrop is testing itself" // not in shared/design: only for ./selftest.sh
            window.isReleasedWhenClosed = false
            window.center()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            for _ in 0..<40 where !(NSApp.isActive && window.isKeyWindow) { try? await Task.sleep(for: .milliseconds(50)) }
            let pid = ProcessInfo.processInfo.processIdentifier
            let ways: [(String, (CGEvent) -> Void)] = [
                ("hid", { $0.post(tap: .cghidEventTap) }), ("session", { $0.post(tap: .cgSessionEventTap) }),
                ("annotated session", { $0.post(tap: .cgAnnotatedSessionEventTap) }), ("to its pid", { $0.postToPid(pid) })]
            for (name, post) in ways {
                KeyProbe.seen = 0; arrived = 0
                let front = NSApp.isActive
                if front {
                    for down in [true, false] {
                        if let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 113, keyDown: down) { event.flags = []; post(event) }
                    }
                }
                try? await Task.sleep(for: .milliseconds(400))
                lines.append("F15, \(name): in front \(front), seen by the tap \(KeyProbe.seen), arrived in the window \(arrived)")
            }
            if let browser = ProcessInfo.processInfo.environment["MICDROP_TEST_BROWSER"].flatMap({ pid_t($0) }) { lines += await inChrome(browser) }
            try? lines.joined(separator: "\n").write(to: report, atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    /// The same ways, in the separate Chrome of ./selftest.sh: F8 goes to the next box there, and the title says which.
    private func inChrome(_ pid: pid_t) async -> [String] {
        let element = AXUIElementCreateApplication(pid)
        func title() -> String {
            guard let window = ScreenReader.attribute(kAXFocusedWindowAttribute, of: element) else { return "(not readable)" }
            return ScreenReader.string(kAXTitleAttribute, of: window as! AXUIElement) ?? ""
        }
        func inFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
        AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        for _ in 0..<80 where !(inFront() && title().contains("ready")) { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(500))
        var lines = ["Chrome: in front \(inFront()), title \(title())"]
        // What it tells about its box with the cursor: only whether it answers, and the kind
        if let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 100, keyDown: true) { event.flags = []; event.post(tap: .cgSessionEventTap) }
        try? await Task.sleep(for: .milliseconds(700))
        func focus(_ from: AXUIElement) -> String {
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(from, kAXFocusedUIElementAttribute as CFString, &value)
            guard error == .success, let value else { return "error \(error.rawValue)" }
            return ScreenReader.string(kAXRoleAttribute, of: value as! AXUIElement) ?? "no kind"
        }
        lines.append("the box, title \(title().prefix(12)): \(focus(element)), asked of the Mac: \(focus(AXUIElementCreateSystemWide()))")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
            let error = AXUIElementSetAttributeValue(element, name as CFString, kCFBooleanTrue)
            var answers: [String] = []
            for _ in 0..<5 { try? await Task.sleep(for: .milliseconds(400)); answers.append(focus(element)) }
            lines.append("after \(name) (\(error.rawValue)): \(answers.joined(separator: ", "))")
        }
        let ways: [(String, (CGEvent) -> Void)] = [
            ("hid", { $0.post(tap: .cghidEventTap) }), ("session", { $0.post(tap: .cgSessionEventTap) }),
            ("annotated session", { $0.post(tap: .cgAnnotatedSessionEventTap) }), ("to its pid", { $0.postToPid(pid) })]
        for (name, post) in ways {
            guard inFront() else { lines.append("F8, \(name): not tried, another window is in front"); continue }
            let before = title()
            KeyProbe.seen = 0
            for down in [true, false] {
                if let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 100, keyDown: down) { event.flags = []; post(event) }
            }
            try? await Task.sleep(for: .milliseconds(700))
            lines.append("F8, \(name): \(title() == before ? "nothing happened" : "arrived"), seen by the tap \(KeyProbe.seen)")
        }
        // One reserved key, as another way to notice it
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), key: EventHotKeyRef?
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in KeyProbe.reserved += 1; return noErr }, 1, &kind, nil, nil)
        let made = RegisterEventHotKey(119, 0, EventHotKeyID(signature: OSType(Typer.mark), id: 1), GetApplicationEventTarget(), 0, &key) == noErr
        for (name, post) in ways where inFront() {
            KeyProbe.reserved = 0
            for down in [true, false] {
                if let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 119, keyDown: down) { event.flags = []; post(event) }
            }
            try? await Task.sleep(for: .milliseconds(400))
            lines.append("End reserved \(made), \(name): noticed \(KeyProbe.reserved)")
        }
        if let key { UnregisterEventHotKey(key) }
        return lines
    }
}
#endif
