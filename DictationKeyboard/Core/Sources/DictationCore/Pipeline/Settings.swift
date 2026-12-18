import Foundation

extension UserDefaults {
    /// Shared App Group defaults; nil when the group is unavailable.
    public static var appGroup: UserDefaults? { UserDefaults(suiteName: AppSettings.appGroupID) }
}

public struct AppSettings: Sendable, Equatable {
    public static let appGroupID = "group.com.bivav.dictation"
    private static let promptKey = "cleanupPrompt"
    private static let maxSecondsKey = "maxRecordingSeconds"

    public var cleanupPrompt: String
    public var maxRecordingSeconds: Int

    public init(cleanupPrompt: String = CleanupPrompt.default, maxRecordingSeconds: Int = 120) {
        self.cleanupPrompt = cleanupPrompt
        self.maxRecordingSeconds = maxRecordingSeconds
    }

    public static func load(from defaults: UserDefaults) -> AppSettings {
        let prompt = defaults.string(forKey: promptKey)
        let seconds = defaults.integer(forKey: maxSecondsKey)
        return AppSettings(cleanupPrompt: (prompt?.isEmpty == false) ? prompt! : CleanupPrompt.default,
                           maxRecordingSeconds: seconds > 0 ? seconds : 120)
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(cleanupPrompt, forKey: Self.promptKey)
        defaults.set(maxRecordingSeconds, forKey: Self.maxSecondsKey)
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
