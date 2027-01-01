import Foundation

/// Nepali letters to English ones the way people text: "हुन्छ, म भोलि आउँछु" is "huncha, ma bholi aauchu". It shares its letters
/// with Hindi, but not the rules: a verb keeps its last "a", छ is "ch", and "को" or "मा" is joined to the word before it.
enum Nepali {
    // MARK: Which language is it?

    /// Words and endings that only one of the two languages has. "के", "को" and "आज" are in both.
    private static let words = set(DevanagariData.nepaliWords)
    private static let hindi = set(DevanagariData.hindiWords)
    private static let endings = list(DevanagariData.nepaliEndings)

    /// Whether this one word can only be Nepali.
    static func isCertain(_ word: String) -> Bool {
        if words.contains(word) { return true }
        if hindi.contains(word) || Hinglish.english[word] != nil || ends(word, "डियो") { return false } // रेडियो
        return endings.contains { ends(word, $0) } || split(word).map { words.contains($0.before) || Hinglish.english[$0.before] != nil } ?? false // हामीले, अफिसमा
            || ends(word, "ेर") && word.unicodeScalars.count > 3 // गरेर, but not the Hindi देर
    }

    /// Which of these words are Nepali: all of them or none, whichever language has more. When that can't be told, only those
    /// that are certain.
    static func choose(from said: [String]) -> (String) -> Bool {
        let nepali = said.filter(isCertain).count, others = said.filter(hindi.contains).count
        if nepali == others { return isCertain }
        return { _ in nepali > others }
    }

    private static let neverEnglish = set(DevanagariData.neverEnglish)

    /// Whether the rules know this word, with or without an ending, or it has the ending of a Nepali verb. All others can be English.
    static func knows(_ word: String) -> Bool {
        func isKnown(_ word: String) -> Bool {
            words.contains(word) || hindi.contains(word) || neverEnglish.contains(word) || usual[word] != nil || Hinglish.knows(word)
        }
        if isKnown(word) { return true }
        if let before = split(word)?.before { return isKnown(before) }
        return !ends(word, "डियो") && endings.contains { ends(word, $0) } // स्टुडियो
    }

    // MARK: How it is written

    /// Where people write something else than what the rules give, and where the last "a" stays or goes against them.
    private static let usual = pairs(DevanagariData.nepaliUsual)

    /// Joined to a word. The word before them ends as if it stood alone: घर is "ghar", so घरमा is "gharma".
    private static let joined = pairs(DevanagariData.nepaliJoined).sorted { $0.key.unicodeScalars.count > $1.key.unicodeScalars.count }

    private static let consonants: [Character: String] = Hinglish.consonants.merging(["छ": "ch", "फ": "f", "व": "w"]) { $1 }
    private static let signs: [Character: String] = [
        "ा": "a", "ि": "i", "ी": "i", "ु": "u", "ू": "u", "ृ": "ri", "े": "e", "ै": "ai", "ो": "o", "ौ": "au", "ॉ": "o", "ॅ": "e", "्": ""]
    private static let vowels: [Character: String] = [
        "अ": "a", "आ": "a", "इ": "i", "ई": "i", "उ": "u", "ऊ": "u", "ऋ": "ri", "ए": "e", "ऐ": "ai", "ओ": "o", "औ": "au", "ऑ": "o", "ऍ": "e"]

    static func spell(_ word: String) -> String {
        if let known = usual[word] ?? Hinglish.english[word] { return known }
        if let (before, letters) = split(word) { return spell(before) + (Hinglish.english[before] == nil ? "" : " ") + letters }
        let letters = Array(word.replacingOccurrences(of: "ज्ञ", with: "ग्य").unicodeScalars).map(Character.init)
        var result = "", syllables = 0
        for (i, letter) in letters.enumerated() {
            let next = i + 1 < letters.count ? letters[i + 1] : nil
            if let consonant = consonants[letter] {
                let after = letters[(i + 1)...].first { $0 != "़" }
                // विचार is "bichar", but वा is "wa"
                result += letter == "व" && i == 0 && (after == "ि" || after == "ी" || after.map { signs[$0] == nil } ?? false) ? "b" : consonant
                if let after, signs[after] != nil { continue }
                if after != nil || keepsLastA(letters) { result += "a"; syllables += 1 }
            } else if let vowel = signs[letter] ?? vowels[letter] {
                if !vowel.isEmpty { syllables += 1 }
                result += letter == "आ" && i == 0 ? "aa" : vowel
            } else if letter == "ं", let next, consonants[next] != nil {
                result += "पफबभम".contains(next) ? "m" : "n" // ँ, and ं at the end, are not written: कहाँ is "kaha"
            }
        }
        // One syllable that ends in a consonant: काम is "kaam", याद is "yaad"
        if syllables == 1, letters.count > 2, letters.contains("ा"), let last = letters.last, consonants[last] != nil {
            result = result.replacingOccurrences(of: "a", with: "aa")
        }
        return result.replacingOccurrences(of: "chch", with: "cch")
    }

    private static func split(_ word: String) -> (before: String, joined: String)? {
        for (ending, letters) in joined where ends(word, ending) {
            let before = String(String.UnicodeScalarView(word.unicodeScalars.dropLast(ending.unicodeScalars.count)))
            if !before.isEmpty { return (before, letters) }
        }
        return nil
    }

    /// Whether the "a" that the last consonant has by itself is said: in verbs and after two consonants, but not in घर or काम.
    private static func keepsLastA(_ letters: [Character]) -> Bool {
        let word = String(letters), last = letters[letters.count - 1]
        if letters.count == 1 || "छयह".contains(last) { return true }
        if letters[letters.count - 2] == "्" { return !"टड".contains(last) || ends(word, "ष्ट") } // पोस्ट and कार्ड are English
        return letters.count > 2 && list("ेर एर ेन एन ैन इन उन ्दिन").contains { ends(word, $0) }
    }

    /// By single signs. Swift takes "न्छ" for one letter, or for a part of one.
    private static func ends(_ word: String, _ ending: String) -> Bool {
        word.unicodeScalars.reversed().starts(with: ending.unicodeScalars.reversed())
    }

    /// Also by single signs: a space with a vowel sign after it is one letter for Swift.
    private static func list(_ text: String) -> [String] {
        text.unicodeScalars.split { CharacterSet.whitespacesAndNewlines.contains($0) }.map { String(String.UnicodeScalarView($0)).decomposedStringWithCanonicalMapping }
    }
    private static func set(_ text: String) -> Set<String> { Set(list(text)) }
    static func pairs(_ text: String) -> [String: String] {
        text.split(separator: ",").reduce(into: [:]) { all, pair in
            let two = list(String(pair))
            if two.count == 2 { all[two[0]] = two[1] }
        }
    }
}
