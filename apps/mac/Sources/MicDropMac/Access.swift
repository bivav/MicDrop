import AppKit

/// What macOS lets MicDrop do in other apps. Until 27.3 that is Accessibility: all or nothing. Since then it can be allowed
/// for some apps only. It may type there, but it is shown no keys, not even while one of those is in front.
enum Access: Equatable {
    case none, someApps, allApps

    static var now: Access { of(newer: names != nil, all: names.map { asked(for: $0.all) } ?? false, any: AXIsProcessTrusted()) }

    /// Newer: nothing has to be allowed first, as macOS asks about an app the first time you talk in it.
    static func of(newer: Bool, all: Bool, any: Bool) -> Access { newer ? all ? .allApps : .someApps : any ? .allApps : .none }

    /// Whether what we type arrives in this app.
    static func isAllowed(in pid: pid_t) -> Bool {
        guard names != nil else { return AXIsProcessTrusted() }
        if now == .allApps || pid == ProcessInfo.processInfo.processIdentifier { return true }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.map { asked(for: $0 as CFString) } ?? false
    }

    static let isPerApp = names != nil

    /// Only looks, macOS asks the user nothing.
    private static func asked(for target: CFString) -> Bool {
        guard let names else { return false }
        return AXIsProcessTrustedWithOptions([names.target: target] as CFDictionary)
    }

    /// Looked up by name, so that MicDrop can still be built with an Xcode from before 27.3. Nil on an older macOS.
    private nonisolated(unsafe) static let names: (target: CFString, all: CFString)? = {
        func name(_ symbol: String) -> CFString? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), symbol)?.assumingMemoryBound(to: CFString.self).pointee // -2: RTLD_DEFAULT
        }
        guard let target = name("kAXTrustedCheckOptionTargetBundleIdentifier"), let all = name("kAXTrustedCheckTargetAllApplications") else { return nil }
        return (target, all)
    }()
}
