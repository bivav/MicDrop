import Foundation

/// Whether iOS asks the user before MicDrop may read a copy, as far as that was noticed: iOS tells no app. The app and the keyboard
/// share it, as they share the setting.
public struct PasteAccess: @unchecked Sendable {
    private static let askedKey = "pasteIsAsked", unreadKey = "pasteUnread", settingsKey = "pasteWasInSettings"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .appGroup ?? .standard) { self.defaults = defaults }

    /// iOS asked about the last copy, so it would about the next. No other one is read until the user was in the iPhone's settings, or
    /// opens Clipboard.
    public var isAsked: Bool {
        get { defaults.bool(forKey: Self.askedKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.askedKey) }
    }

    /// The copy that iOS asked about or didn't give, as the system counts them. Nil once one could be read without a question.
    var unread: String? {
        get { defaults.string(forKey: Self.unreadKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.unreadKey) }
    }

    /// The last copy wasn't kept, or the next one won't be: the user is told why.
    public var keepsNothing: Bool { isAsked || unread != nil }

    /// A copy could be read, or the user turned it on: that is asking for it, so iOS may ask as well.
    public func startOver() { (isAsked, unread) = (false, nil) }

    /// The user is on the way to MicDrop's page in the iPhone's settings. The app or the keyboard, whichever is back first, looks again.
    public func openedSettings() { defaults.set(true, forKey: Self.settingsKey) }
    public var wasInSettings: Bool { defaults.bool(forKey: Self.settingsKey) }

    /// True once.
    func isBackFromSettings() -> Bool {
        guard wasInSettings else { return false }
        defaults.removeObject(forKey: Self.settingsKey)
        return true
    }
}
