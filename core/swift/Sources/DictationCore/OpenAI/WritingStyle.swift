import Foundation

/// How what you say is written, and what can be done with a message: the three options of the iPhone, the same everywhere.
public enum WritingStyle: String, CaseIterable, Sendable, Codable {
    case raw, balanced, polish

    public static let `default`: WritingStyle = .balanced

    public var title: String {
        switch self {
        case .raw: Strings.Level.raw
        case .balanced: Strings.Level.balanced
        case .polish: Strings.Strip.polish
        }
    }

    public var summary: String {
        switch self {
        case .raw: Strings.Settings.rawSummary
        case .balanced: Strings.Settings.balancedSummary
        case .polish: Strings.Settings.polishSummary
        }
    }

    /// For a while there was Shorten in the place of Balanced.
    init?(stored: String) { self.init(rawValue: stored == "shorter" ? Self.balanced.rawValue : stored) }

    /// The next one, for the button on the keyboard. A dictation that is already being tidied up can't become Raw.
    public func next(withRaw: Bool = true) -> WritingStyle {
        let all = Self.allCases.filter { withRaw || $0 != .raw }
        return all.firstIndex(of: self).map { all[($0 + 1) % all.count] } ?? all[0]
    }

    /// The prompt for a dictation. Raw asks nothing; when a dictation needs one anyway, it is Balanced.
    public func prompt(script: OutputScript = .romanized) -> String {
        CleanupPrompt.prompt(for: self == .polish ? .polished : .balanced, script: script)
    }
}
