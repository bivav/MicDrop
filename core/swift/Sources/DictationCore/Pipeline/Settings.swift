import Foundation

extension UserDefaults {
    /// Shared App Group defaults; nil when the group is unavailable.
    public static var appGroup: UserDefaults? { UserDefaults(suiteName: AppSettings.appGroupID) }
}

public struct AppSettings: Sendable, Equatable {
    /// From Info.plist key "AppGroup", which each builder's MICDROP_ID fills in; the fallback is for unit tests.
    public static let appGroupID = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String
        ?? "group.com.bivav.dictation"
    private static let levelKey = "cleanupLevel"
    private static let customPromptKey = "customCleanupPrompt"
    private static let maxSecondsKey = "maxRecordingSeconds"
    private static let swipeKey = "swipeTyping"
    private static let clipboardKey = "keepsClipboard"

    public var cleanupLevel: CleanupLevel
    public var customCleanupPrompt: String
    public var maxRecordingSeconds: Int
    /// Sliding across the letters of a word types it.
    public var swipeTyping: Bool
    /// Text that is copied is kept in `ClipboardStore`.
    public var keepsClipboard: Bool

    public init(cleanupLevel: CleanupLevel = .default, customCleanupPrompt: String = "", maxRecordingSeconds: Int = 120,
                swipeTyping: Bool = true, keepsClipboard: Bool = false) {
        self.cleanupLevel = cleanupLevel
        self.customCleanupPrompt = customCleanupPrompt
        self.maxRecordingSeconds = maxRecordingSeconds
        self.swipeTyping = swipeTyping
        self.keepsClipboard = keepsClipboard
    }

    /// True when a non-blank custom prompt is set (it overrides the level).
    public var hasCustomPrompt: Bool {
        !customCleanupPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The system prompt to send: a non-blank custom prompt wins, otherwise the level's prompt.
    public var effectivePrompt: String {
        hasCustomPrompt ? customCleanupPrompt : CleanupPrompt.prompt(for: cleanupLevel)
    }

    /// The system prompt for a dictation that ended with a language command (`script`), or none (nil).
    public func effectivePrompt(script: OutputScript?) -> String {
        hasCustomPrompt ? CleanupPrompt.custom(customCleanupPrompt, script: script)
                        : CleanupPrompt.prompt(for: cleanupLevel, script: script ?? .romanized)
    }

    public static func load(from defaults: UserDefaults) -> AppSettings {
        let level = defaults.string(forKey: levelKey).flatMap(CleanupLevel.init(rawValue:)) ?? .default
        let seconds = defaults.integer(forKey: maxSecondsKey)
        return AppSettings(cleanupLevel: level,
                           customCleanupPrompt: defaults.string(forKey: customPromptKey) ?? "",
                           maxRecordingSeconds: seconds > 0 ? seconds : 120,
                           swipeTyping: defaults.object(forKey: swipeKey) as? Bool ?? true,
                           keepsClipboard: defaults.bool(forKey: clipboardKey))
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(cleanupLevel.rawValue, forKey: Self.levelKey)
        defaults.set(customCleanupPrompt, forKey: Self.customPromptKey)
        defaults.set(maxRecordingSeconds, forKey: Self.maxSecondsKey)
        defaults.set(swipeTyping, forKey: Self.swipeKey)
        defaults.set(keepsClipboard, forKey: Self.clipboardKey)
    }
}

/// Permission/setup state shared by the app and keyboard through `status.json` in the shared container.
public struct SetupStatus: Codable, Equatable, Sendable {
    public var micGranted: Bool?
    public var fullAccess: Bool?

    public init(micGranted: Bool? = nil, fullAccess: Bool? = nil) {
        self.micGranted = micGranted
        self.fullAccess = fullAccess
    }

    private static func fileURL(_ directory: URL) -> URL { directory.appendingPathComponent("status.json") }

    public static func read(from directory: URL) -> SetupStatus {
        guard let data = try? Data(contentsOf: fileURL(directory)),
              let status = try? JSONDecoder().decode(SetupStatus.self, from: data) else { return SetupStatus() }
        return status
    }

    /// Read-modify-write: non-nil fields of `self` overwrite the stored ones.
    public func merged(into directory: URL) throws {
        var current = Self.read(from: directory)
        if let micGranted { current.micGranted = micGranted }
        if let fullAccess { current.fullAccess = fullAccess }
        try JSONEncoder().encode(current).write(to: Self.fileURL(directory), options: .atomic)
    }
}
