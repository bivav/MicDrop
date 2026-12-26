import Foundation

/// Prompt for the star: rewrite what the user typed so that it reads well, without changing what it says.
public enum PolishPrompt {
    public static func userMessage(for text: String) -> String { ProofreadPrompt.userMessage(for: text) }

    /// True when `polished` can be a rewrite of `original`: not empty, not so short or long that it must be an answer,
    /// and with every longer number, link and @name still in it.
    public static func isPlausible(original: String, polished: String) -> Bool {
        let a = Double(original.count), b = Double(polished.count)
        guard b > 0, b >= min(0.45 * a, 12 + 0.2 * a), b <= longest(a) else { return false }
        return keepsFacts(original, polished)
    }

    /// Longer than this it is an answer, for a message of so many characters.
    static func longest(_ characters: Double) -> Double { 1.6 * characters + 24 }

    /// Every longer number, link and @name is still there.
    static func keepsFacts(_ original: String, _ rewritten: String) -> Bool {
        keepsNumbers(original, rewritten) && keepsLinks(original, rewritten)
    }

    /// Two digits or more: a single one may be a word ("2nite", "4 u"). 10,000 is still 10000, and so is १००००.
    private static func keepsNumbers(_ original: String, _ polished: String) -> Bool {
        let digit: (Character) -> Character? = { $0.unicodeScalars.first?.properties.numericType == .decimal ? $0.wholeNumberValue.map { Character("\($0)") } : nil }
        let digits = String(polished.compactMap(digit))
        return original.split { digit($0) == nil }.allSatisfy { $0.count < 2 || digits.contains(String($0.compactMap(digit))) }
    }

    private static func keepsLinks(_ original: String, _ polished: String) -> Bool {
        let after = polished.lowercased()
        return original.lowercased().split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:()[]<>\"'“”‘’")) }
            .filter(isLink)
            .allSatisfy { after.contains($0) }
    }

    /// A link, a mail address or a @name. Without "https" only when it can't be two words with a forgotten space ("ok.so").
    private static func isLink(_ word: String) -> Bool {
        if word.contains("://") || word.hasPrefix("www.") { return true }
        if let at = word.firstIndex(of: "@") { return at == word.startIndex ? word.count > 1 : word[at...].contains(".") }
        let site = word.prefix { $0 != "/" }, end = site.split(separator: ".").last.map(String.init) ?? ""
        guard site.contains("."), site.first != ".", site.contains(where: \.isLetter) else { return false }
        return site.count < word.count || ["com", "org", "net", "edu", "gov", "io", "np"].contains(end)
    }
}
