import Foundation

/// How what you say is written, and what can be done with a message: the three options of the iPhone, the same everywhere.
public enum WritingStyle: String, CaseIterable, Sendable, Codable {
    case raw, shorter, polish

    public static let `default`: WritingStyle = .polish

    public var title: String {
        switch self {
        case .raw: Strings.Level.raw
        case .shorter: Strings.Strip.shorten
        case .polish: Strings.Strip.polish
        }
    }

    public var summary: String {
        switch self {
        case .raw: Strings.Settings.rawSummary
        case .shorter: Strings.Settings.shortenSummary
        case .polish: Strings.Settings.polishSummary
        }
    }

    /// The next one, for the button on the keyboard. A dictation that is already being tidied up can't become Raw.
    public func next(withRaw: Bool = true) -> WritingStyle {
        let all = Self.allCases.filter { withRaw || $0 != .raw }
        return all.firstIndex(of: self).map { all[($0 + 1) % all.count] } ?? all[0]
    }

    /// The prompt for a dictation. Raw asks nothing; when a dictation needs one anyway, it is Polish.
    public func prompt(script: OutputScript = .romanized) -> String {
        self == .shorter ? CleanupPrompt.prompt(rules: Prompts.styleShorter, script: script)
            : CleanupPrompt.prompt(for: .balanced, script: script)
    }
}
