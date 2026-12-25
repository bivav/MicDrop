import Foundation

/// An iPhone's clipboard, or a pretend one in tests. Only `text()` can make iOS ask the user.
public protocol PhoneClipboard: Sendable {
    /// Goes up with every copy, and starts again when the phone does.
    var changeCount: Int { get }
    var hasStrings: Bool { get }
    /// Nil when the user doesn't allow it. Takes as long as the user does to answer, or another device to send it.
    func text() -> String?
}

/// Reads each copy once, however often it is asked to look, because iOS can ask the user every time.
public final class CopyReader: @unchecked Sendable {
    public enum Look: Sendable { case nothingNew, looked, refused }

    /// For all keyboards of this process: iOS makes a new one each time it opens.
    public static let shared = CopyReader()

    private let boot: String
    private let lock = NSLock()
    /// The copy looked at last. `ClipboardStore` remembers it too, but can't when the disk is full.
    private var seen: String?
    private var isReading = false
    private var refused = false

    public init(boot: String = CopyReader.thisBoot) { self.boot = boot }

    /// The last copy with text in it couldn't be read.
    public var wasRefused: Bool { lock.withLock { refused } }

    /// Not for the main thread: see `PhoneClipboard.text()`.
    public func look(at clipboard: any PhoneClipboard, keepingIn store: ClipboardStore) -> Look {
        let marker = "\(boot) \(clipboard.changeCount)"
        guard lock.withLock({
            guard !isReading, seen != marker else { return false }
            isReading = true
            return true
        }) else { return .nothingNew }
        var isRefused: Bool?
        defer {
            lock.withLock {
                seen = marker
                isReading = false
                if let isRefused { refused = isRefused }
            }
        }
        guard store.isNew(marker) else { return .nothingNew }
        let hasText = clipboard.hasStrings
        let text = hasText ? clipboard.text() : nil
        try? store.take(text, marker: marker)
        isRefused = hasText && text == nil
        return isRefused == true ? .refused : .looked
    }

    /// Another one each time the phone starts.
    public static let thisBoot: String = {
        var size = 0
        if sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 {
            var name = [UInt8](repeating: 0, count: size)
            if sysctlbyname("kern.bootsessionuuid", &name, &size, nil, 0) == 0 {
                return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
            }
        }
        // It changes when the clock is set, too. The worst of that is that a copy is looked at twice.
        var time = timeval()
        size = MemoryLayout<timeval>.size
        sysctlbyname("kern.boottime", &time, &size, nil, 0)
        return String(time.tv_sec)
    }()
}
