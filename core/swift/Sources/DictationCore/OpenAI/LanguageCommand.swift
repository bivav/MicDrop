import Foundation

/// The language and letters a dictation is written in.
public enum OutputScript: Hashable, Sendable {
    /// Nepali/Hindi in English letters, as people text ("k cha bro"). The default.
    case romanized
    /// Nepali words in Devanagari, English words in English letters.
    case nepali
    /// Hindi words in Devanagari, English words in English letters.
    case hindi
    /// Everything in this language, whatever was spoken: the choice in Settings. Never what was said at the end, see `parse`.
    case always(WritingLanguage)

    public var isAlways: Bool { if case .always = self { true } else { false } }
}

/// What can be chosen in Settings to always write in.
public enum WritingLanguage: String, Sendable, CaseIterable {
    case english, hinglish, hindi, nepali, romanizedNepali, punjabi, kannada, japanese

    public var title: String {
        switch self {
        case .english: Strings.Language.english
        case .hinglish: Strings.Language.hinglish
        case .hindi: Strings.Language.hindi
        case .nepali: Strings.Language.nepali
        case .romanizedNepali: Strings.Language.romanizedNepali
        case .punjabi: Strings.Language.punjabi
        case .kannada: Strings.Language.kannada
        case .japanese: Strings.Language.japanese
        }
    }
}

/// A spoken language command at the very end of a dictation: "… in Nepali", "… Hindi mein", "… in English".
public enum LanguageCommand {
    public struct Parsed: Equatable, Sendable {
        /// The transcript without the command.
        public let text: String
        /// The script asked for, or nil when no command was spoken (use the default).
        public let script: OutputScript?
        /// As it was said, for when no AI writes it: in English letters, unless others were asked for, and with the signs of `RawText`.
        public var asSaid: String {
            switch script {
            case nil, .romanized, .always: RawText.write(EnglishLetters.spellOut(text))
            case .nepali, .hindi: RawText.write(text)
            }
        }
        /// It was heard in Nepali letters, with words that can be English ones. No rule knows how all of those are spelled: see
        /// `OpenAIClient.asSaid`.
        public var needsSpelling: Bool { (script == nil || script == .romanized) && HeardEnglish.isIn(text) }

        /// With the English words as `answer` spells them. Nothing else of it is taken: Raw is never anything else than what was said.
        func asSaid(spelled answer: String) -> String {
            needsSpelling ? Parsed(text: HeardEnglish.write(answer, into: text), script: script).asSaid : asSaid
        }
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static let command: NSRegularExpression = {
        // Latin and Devanagari spellings the transcriber produces for the language names.
        let lang = "nepali|nepaali|napali|nepalese|hindi|hindee|english|नेपाली|हिंदी|हिन्दी|अंग्रेजी|अङ्ग्रेजी|इंग्लिश"
        let pattern = """
        (?:^|(?<=[\\s,.;:!?।…—-]))\
        (?:\
        (?:(?:and|now)\\s+)?(?:in|इन)\\s+(\(lang))(?:\\s+(?:language|script|भाषा))?\
        |(\(lang))\\s*(?:भाषामा|मा|में|मे|ma|maa|mein|mai|me)\
        )\
        (?:\\s+(?:please|pls|plz))?[\\s.,!?।…]*$
        """
        return regex(pattern)
    }()

    /// "… write it" right before "in Nepali" belongs to the command, unless someone does it: "I can write it in Nepali".
    private static let request = regex("""
        (?:^|(?<!\\b(?:i|you|we|they|he|she|people|to|or|how|can|can't|cannot|could|would|will|should|must|not|don't|\
        didn't|never|always|only|just|let's|me|him|her|them|did|do|does|and|now|then|please|\
        i'll|you'll|we'll|they'll|he'll|she'll)\\s))\
        \\b(?:(?:and|now|then|please)\\s+)*(?:write|type|say|send)(?:\\s+(?:it|this|that))?$
        """)

    /// The sentence itself is about a language: "How do you say that in Nepali?", "The movie is in Hindi."
    private static let aboutLanguage = regex("""
        \\b(?:say|says|said|saying|speak|speaks|spoke|spoken|speaking|talk|talks|talked|talking|write|writes|wrote|written|\
        writing|read|reads|reading|spell|pronounce|translate|translated|called)(?:\\s+\\S+){0,2}$\
        |\\bhow\\b.*\\b(?:say|spell|write|pronounce|translate)\\b\
        |\\bwhat\\b.*\\b(?:does\\b.*\\bmean|do\\s+(?:you|they|we)\\s+call)\\b\
        |(?:\\b(?:is|are|was|were|be|been|isn't|wasn't)|\\b(?:it|that|he|she|what)['’]s)$
        """)

    /// Splits a trailing language command off `transcript`. A transcript that is only a command is left as-is.
    public static func parse(_ transcript: String) -> Parsed {
        let ns = transcript as NSString
        guard let match = command.firstMatch(in: transcript, range: NSRange(location: 0, length: ns.length)) else {
            return Parsed(text: transcript, script: nil)
        }
        let name = (1...2).compactMap { i -> String? in
            let r = match.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r).lowercased()
        }.first ?? ""
        var before = ns.substring(to: match.range.location)
        if match.range(at: 1).location != NSNotFound {
            let start = before.lastIndex { ".,;:!?।…—\n".contains($0) }.map(before.index(after:)) ?? before.startIndex
            let clause = before[start...].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "’", with: "'")
            let all = NSRange(location: 0, length: (clause as NSString).length)
            if let asked = request.firstMatch(in: clause, range: all) {
                before = before[..<start] + " " + (clause as NSString).substring(to: asked.range.location)
            } else if aboutLanguage.firstMatch(in: clause, range: all) != nil {
                return Parsed(text: transcript, script: nil)
            }
        }
        // Keep sentence-ending punctuation before the command; drop a dangling comma or dash.
        let text = before
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:—-")))
        guard !text.isEmpty else { return Parsed(text: transcript, script: nil) }
        let script: OutputScript
        switch name {
        case "nepali", "nepaali", "napali", "nepalese", "नेपाली": script = .nepali
        case "hindi", "hindee", "हिंदी", "हिन्दी": script = .hindi
        default: script = .romanized
        }
        return Parsed(text: text, script: script)
    }
}
