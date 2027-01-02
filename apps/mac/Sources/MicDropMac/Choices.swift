import Foundation

/// How much of what was said is cut before it is typed.
enum Shortening: String, CaseIterable, Codable, Sendable {
    case off, light, medium, strong

    var title: String {
        switch self {
        case .off: MacText.Settings.off
        case .light: MacText.Settings.light
        case .medium: MacText.Settings.medium
        case .strong: MacText.Settings.strong
        }
    }

    /// A whole sentence, shown under the levels.
    var explanation: String {
        switch self {
        case .off: MacText.Settings.offHint
        case .light: MacText.Settings.lightHint
        case .medium: MacText.Settings.mediumHint
        case .strong: MacText.Settings.strongHint
        }
    }
}

/// The two settings, the same in the card and by voice.
struct Choices: Equatable, Sendable {
    var english = false
    var shortening = Shortening.off
}

/// What an order changes, such as "mic drop, turn on English". Nil: leave it.
struct ChoiceChange: Equatable, Sendable {
    var english: Bool?
    var shortening: Shortening?

    var isEmpty: Bool { english == nil && shortening == nil }

    func applied(to old: Choices) -> Choices {
        Choices(english: english ?? old.english, shortening: shortening ?? old.shortening)
    }

    /// What the pointer says once it is changed.
    var message: String {
        [english.map { $0 ? MacText.Note.englishOn : MacText.Note.englishOff }, shortening.map { MacText.Note.shortening(level: $0.title.lowercased()) }]
            .compactMap { $0 }.joined(separator: ". ")
    }
}

@MainActor
final class ChoiceStore: ObservableObject {
    @Published var now: Choices {
        didSet {
            guard now != oldValue else { return }
            defaults?.set(now.english, forKey: "alwaysEnglish")
            defaults?.set(now.shortening.rawValue, forKey: "shortening")
        }
    }
    /// Kept apart from the other two: it is picked by pressing it, never by voice.
    @Published var shortcut: Shortcut {
        didSet { if shortcut != oldValue { defaults?.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") } }
    }
    /// Off: what you say is forgotten once it is typed.
    @Published var savesHistory: Bool { didSet { if savesHistory != oldValue { defaults?.set(savesHistory, forKey: "saveHistory") } } }
    /// On: text that is copied is kept, see `shared/features/clipboard.md`.
    @Published var keepsClipboard: Bool { didSet { if keepsClipboard != oldValue { defaults?.set(keepsClipboard, forKey: "keepsClipboard") } } }
    /// On: it listens by itself while the cursor is in a text box (`BoxListener`).
    @Published var listensInBoxes: Bool { didSet { if listensInBoxes != oldValue { defaults?.set(listensInBoxes, forKey: "listensInBoxes"); isDropped = false } } }
    /// Whoever drops the mic then wants it gone: it listens in no box until the shortcut calls it back, also after a restart.
    @Published var isDropped: Bool { didSet { if isDropped != oldValue { defaults?.set(isDropped, forKey: "isDropped") } } }
    /// After a tap, and while it listens by itself: what is said is written along, phrase by phrase, and put right at every pause
    /// (`BoxWriter`). Switches of their own, so listening by itself doesn't turn them on.
    @Published var typesAlong: Bool { didSet { if typesAlong != oldValue { defaults?.set(typesAlong, forKey: "typesAlong") } } }
    @Published var fixesAtPause: Bool { didSet { if fixesAtPause != oldValue { defaults?.set(fixesAtPause, forKey: "fixesAtPause") } } }
    /// On: a whistle presses Return while the cursor is in a text box (`Whistler`).
    @Published var whistleSends: Bool { didSet { if whistleSends != oldValue { defaults?.set(whistleSends, forKey: "whistleSends") } } }
    private let defaults: UserDefaults?

    /// `nil` keeps nothing, for the self-test.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        shortcut = (defaults?.data(forKey: "shortcut")).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .end
        savesHistory = defaults?.object(forKey: "saveHistory") as? Bool ?? true
        keepsClipboard = defaults?.bool(forKey: "keepsClipboard") ?? false
        listensInBoxes = defaults?.bool(forKey: "listensInBoxes") ?? false
        isDropped = defaults?.bool(forKey: "isDropped") ?? false
        whistleSends = defaults?.bool(forKey: "whistleSends") ?? false
        typesAlong = defaults?.bool(forKey: "typesAlong") ?? false
        fixesAtPause = defaults?.bool(forKey: "fixesAtPause") ?? false
        now = Choices(english: defaults?.bool(forKey: "alwaysEnglish") ?? false,
                      shortening: defaults?.string(forKey: "shortening").flatMap(Shortening.init) ?? .off)
    }
}
