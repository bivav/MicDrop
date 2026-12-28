#if os(iOS)
import UIKit

/// The iPhone's own clipboard.
public struct SystemClipboard: PhoneClipboard {
    /// Not documented: only that it came from another device. Without it a copy that didn't arrive counts as one that was refused.
    private static let remote = "com.apple.is-remote-clipboard"

    public init() {}

    public var changeCount: Int { UIPasteboard.general.changeCount }
    public var hasStrings: Bool { UIPasteboard.general.hasStrings }

    public func text() -> CopyRead {
        let started = ContinuousClock.now, question = PasteQuestion()
        func on(_ names: [Notification.Name], _ happened: @escaping @Sendable () -> Void) -> [any NSObjectProtocol] {
            names.map { NotificationCenter.default.addObserver(forName: $0, object: nil, queue: nil) { _ in happened() } }
        }
        let watching = on([UIApplication.willResignActiveNotification, .NSExtensionHostWillResignActive]) { question.becameInactive(after: .now - started) }
            + on([UIApplication.didBecomeActiveNotification, .NSExtensionHostDidBecomeActive]) { question.becameActive() }
            + on([UIApplication.didEnterBackgroundNotification, .NSExtensionHostDidEnterBackground]) { question.wentAway() }
        defer { watching.forEach(NotificationCenter.default.removeObserver) }
        let isRemote = UIPasteboard.general.contains(pasteboardTypes: [Self.remote])
        let text = UIPasteboard.general.string
        return CopyRead(text: text, wasAsked: question.wasAsked(), isRefused: text == nil && !isRemote)
    }
}
#endif
