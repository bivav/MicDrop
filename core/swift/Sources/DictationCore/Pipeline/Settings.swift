import Foundation

extension UserDefaults {
    /// Shared App Group defaults; nil when the group is unavailable.
    public static var appGroup: UserDefaults? { UserDefaults(suiteName: AppSettings.appGroupID) }
}

public struct AppSettings: Sendable, Equatable {
    /// From Info.plist key "AppGroup", which each builder's MICDROP_ID fills in; the fallback is for unit tests.
    public static let appGroupID = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String
        ?? "group.com.bivav.dictation"
    /// Opens the app on its Settings, also from the keyboard, whose own ID is the app's and one word more.
    public static let address: URL? = {
        let id = Bundle.main.bundleIdentifier ?? ""
        return URL(string: (id.hasSuffix(".keyboard") ? String(id.dropLast(".keyboard".count)) : id) + "://settings")
    }()
    private static let styleKey = "writingStyle"
    /// Before the three options, Raw was a switch of its own beside Light, Balanced and Polished.
    private static let oldRawKey = "keyboardRaw"
    private static let customPromptKey = "customCleanupPrompt"
    private static let maxSecondsKey = "maxRecordingSeconds"
    private static let swipeKey = "swipeTyping"
    private static let clipboardKey = "keepsClipboard"
    private static let historyKey = "keepsHistory"
    private static let liveKey = "typesRawLive"
    private static let writesInKey = "writesIn"
    private static let namesKey = "names"
    private static let withoutKeysKey = "keyboardWithoutKeys"
    private static let byItselfKey = "listensByItself"
    private static let whistleKey = "whistlePressesReturn"
    private static let droppedKey = "isMicDropped"

    /// How the next dictation is written: chosen on the keyboard or in the app.
    public var style: WritingStyle
    /// The user's own words for how Polish writes a dictation.
    public var customCleanupPrompt: String
    public var maxRecordingSeconds: Int
    /// Sliding across the letters of a word types it.
    public var swipeTyping: Bool
    /// Text that is copied is kept in `ClipboardStore`.
    public var keepsClipboard: Bool
    /// What was said stays in `HistoryStore`. Off, it is deleted once it is typed.
    public var keepsHistory: Bool
    /// Raw is typed while it is said. OpenAI asks about four times as much for that as for a recording, so it is off at first.
    public var typesRawLive: Bool
    /// What is said in any language is written in this one, in every style. Nil: in the language it was said in.
    public var writesIn: WritingLanguage?
    /// Names a dictation should spell right, see `SpokenNames`.
    public var names: [String]
    /// The keyboard is only its bar: the mic and a few buttons.
    public var withoutKeys: Bool
    /// The keyboard listens as soon as it is in a box, and writes at every pause.
    public var listensByItself: Bool
    /// A whistle presses Return.
    public var whistlePressesReturn: Bool

    public init(style: WritingStyle = .default, customCleanupPrompt: String = "", maxRecordingSeconds: Int = 120,
                swipeTyping: Bool = true, keepsClipboard: Bool = false, keepsHistory: Bool = true, typesRawLive: Bool = false,
                writesIn: WritingLanguage? = nil, names: [String] = [], withoutKeys: Bool = false, listensByItself: Bool = false,
                whistlePressesReturn: Bool = false) {
        self.style = style
        self.customCleanupPrompt = customCleanupPrompt
        self.maxRecordingSeconds = maxRecordingSeconds
        self.swipeTyping = swipeTyping
        self.keepsClipboard = keepsClipboard
        self.keepsHistory = keepsHistory
        self.typesRawLive = typesRawLive
        self.writesIn = writesIn
        self.names = names
        self.withoutKeys = withoutKeys
        self.listensByItself = listensByItself
        self.whistlePressesReturn = whistlePressesReturn
    }

    /// Whether the sound goes to OpenAI while it is said. If not, the recording goes there at the end: also when it is written in
    /// another language than it was said in.
    public func typesLive(raw: Bool) -> Bool { raw && typesRawLive && writesIn == nil }

    /// What the speech model should expect. None when everything is written in one language: then any other can be spoken.
    var languages: [String] { writesIn == nil ? TranscriptionHint.languages : [] }

    /// True when a non-blank custom prompt is set (Polish then writes dictations with it).
    public var hasCustomPrompt: Bool {
        !customCleanupPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// What a dictation is written in: what was `asked` at its end, or else the language they all are.
    public func script(asked: OutputScript?) -> OutputScript? {
        guard let writesIn else { return asked }
        return switch asked {
        case nil, .always: .always(writesIn)
        case .romanized: .always(.english) // "… in English": here that is the language, not only its letters
        case .nepali, .hindi: asked
        }
    }

    /// The system prompt to send: the style's, or the user's own and `CleanupPrompt.custom`'s rules in place of Polish's.
    public var effectivePrompt: String { effectivePrompt(script: nil) }

    /// The system prompt for a dictation that ended with a language command (`asked`), or none (nil). `isRaw`: with Raw or a held mic,
    /// which only ask for one when it is always written in one language. All of them have the names.
    public func effectivePrompt(script asked: OutputScript?, isRaw: Bool = false) -> String {
        SpokenNames.told(prompt(script: script(asked: asked), isRaw: isRaw), names)
    }

    private func prompt(script: OutputScript?, isRaw: Bool) -> String {
        if isRaw { return CleanupPrompt.raw(script: script ?? .romanized) }
        return hasCustomPrompt && style != .balanced ? CleanupPrompt.custom(customCleanupPrompt, script: script)
                                                    : style.prompt(script: script ?? .romanized)
    }

    public static func load(from defaults: UserDefaults) -> AppSettings {
        let seconds = defaults.integer(forKey: maxSecondsKey)
        var all = AppSettings(customCleanupPrompt: defaults.string(forKey: customPromptKey) ?? "",
                              maxRecordingSeconds: seconds > 0 ? seconds : 120,
                              swipeTyping: defaults.object(forKey: swipeKey) as? Bool ?? true,
                              keepsClipboard: defaults.bool(forKey: clipboardKey),
                              keepsHistory: defaults.object(forKey: historyKey) as? Bool ?? true,
                              typesRawLive: defaults.bool(forKey: liveKey),
                              writesIn: defaults.string(forKey: writesInKey).flatMap(WritingLanguage.init(rawValue:)),
                              names: defaults.stringArray(forKey: namesKey) ?? [],
                              withoutKeys: defaults.bool(forKey: withoutKeysKey),
                              listensByItself: defaults.bool(forKey: byItselfKey),
                              whistlePressesReturn: defaults.bool(forKey: whistleKey))
        // Before there were three, a custom prompt wrote every dictation. Now it is Polish's
        all.style = defaults.string(forKey: styleKey).flatMap(WritingStyle.init(stored:))
            ?? (defaults.bool(forKey: oldRawKey) ? .raw : all.hasCustomPrompt ? .polish : .default)
        return all
    }

    /// The user dropped the mic while it listened by itself: it stays off in every box until it is called back. Not one of the settings,
    /// as only the keyboard changes it, also while the app has them open. Turning `listensByItself` off forgets it.
    public static func isMicDropped(in defaults: UserDefaults) -> Bool { defaults.bool(forKey: droppedKey) }
    public static func setMicDropped(_ isDropped: Bool, in defaults: UserDefaults) { defaults.set(isDropped, forKey: droppedKey) }

    /// These, with what changed between `old` and `new` and nothing else: the app and the keyboard both write them.
    public func taking(from old: AppSettings, to new: AppSettings) -> AppSettings {
        var all = self
        func take<Value: Equatable>(_ path: WritableKeyPath<AppSettings, Value>) {
            if old[keyPath: path] != new[keyPath: path] { all[keyPath: path] = new[keyPath: path] }
        }
        take(\.style)
        take(\.customCleanupPrompt)
        take(\.maxRecordingSeconds)
        take(\.swipeTyping)
        take(\.keepsClipboard)
        take(\.keepsHistory)
        take(\.typesRawLive)
        take(\.writesIn)
        take(\.names)
        take(\.withoutKeys)
        take(\.listensByItself)
        take(\.whistlePressesReturn)
        return all
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(style.rawValue, forKey: Self.styleKey)
        defaults.set(customCleanupPrompt, forKey: Self.customPromptKey)
        defaults.set(maxRecordingSeconds, forKey: Self.maxSecondsKey)
        defaults.set(swipeTyping, forKey: Self.swipeKey)
        defaults.set(keepsClipboard, forKey: Self.clipboardKey)
        defaults.set(keepsHistory, forKey: Self.historyKey)
        defaults.set(typesRawLive, forKey: Self.liveKey)
        defaults.set(writesIn?.rawValue, forKey: Self.writesInKey)
        defaults.set(names, forKey: Self.namesKey)
        defaults.set(withoutKeys, forKey: Self.withoutKeysKey)
        defaults.set(listensByItself, forKey: Self.byItselfKey)
        defaults.set(whistlePressesReturn, forKey: Self.whistleKey)
        if !listensByItself { defaults.removeObject(forKey: Self.droppedKey) }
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
