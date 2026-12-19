import Foundation

/// The script a dictation is written in.
public enum OutputScript: String, Sendable, Codable, CaseIterable {
    /// Nepali/Hindi in English letters, as people text ("k cha bro"). The default.
    case romanized
    /// Nepali words in Devanagari, English words in English letters.
    case nepali
    /// Hindi words in Devanagari, English words in English letters.
    case hindi
}

/// A spoken language command at the very end of a dictation: "… in Nepali", "… Hindi mein", "… in English".
public enum LanguageCommand {
    public struct Parsed: Equatable, Sendable {
        /// The transcript without the command.
        public let text: String
        /// The script asked for, or nil when no command was spoken (use the default).
        public let script: OutputScript?
    }

    private static let regex: NSRegularExpression = {
        let words = "nepali|nepalese|hindi|english"
        let deva = "नेपाली|हिंदी|हिन्दी|अंग्रेजी|अङ्ग्रेजी|इंग्लिश"
        let pattern = """
        (?:^|(?<=[\\s,.;:!?।…—-]))\
        (?:\
        (?:(?:and|now)\\s+)?(?:(?:write|type|say|send)\\s+(?:it\\s+|this\\s+|that\\s+)?)?in\\s+(\(words))\
        |(\(words))\\s+(?:ma|maa|mein|mai|me)\
        |(\(deva))\\s*(?:मा|में|मे)\
        )\
        (?:\\s+(?:please|pls|plz))?[\\s.,!?।…]*$
        """
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    /// Splits a trailing language command off `transcript`. A transcript that is only a command is left as-is.
    public static func parse(_ transcript: String) -> Parsed {
        let ns = transcript as NSString
        guard let match = regex.firstMatch(in: transcript, range: NSRange(location: 0, length: ns.length)) else {
            return Parsed(text: transcript, script: nil)
        }
        let name = (1...3).compactMap { i -> String? in
            let r = match.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r).lowercased()
        }.first ?? ""
        // Keep sentence-ending punctuation before the command; drop a dangling comma or dash.
        let text = ns.substring(to: match.range.location)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:—-")))
        guard !text.isEmpty else { return Parsed(text: transcript, script: nil) }
        let script: OutputScript
        switch name {
        case "nepali", "nepalese", "नेपाली": script = .nepali
        case "hindi", "हिंदी", "हिन्दी": script = .hindi
        default: script = .romanized
        }
        return Parsed(text: text, script: script)
    }
}
