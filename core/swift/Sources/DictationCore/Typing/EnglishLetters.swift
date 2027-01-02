import Foundation

/// Hindi and Nepali are typed in English letters: on the Mac always, on the iPhone unless "in Nepali" or "in Hindi" was said.
public enum EnglishLetters {
    /// True when there is a letter of another script in it, such as हिंदी. Emojis, symbols and é are fine.
    public static func missing(in text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x24F && !(0x1E00...0x1EFF).contains($0.value) }
    }

    /// Without the internet: Hindi as people text it (`Hinglish`), other scripts letter by letter, which is only readable.
    public static func spellOut(_ text: String) -> String {
        guard missing(in: text) else { return text }
        let text = Hinglish.write(text)
        guard missing(in: text) else { return text }
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
    }

    /// Hinglish or Romanized Nepali with a sentence or a word in Hindi letters in it, as the AI writes it now and then: all of it in
    /// English letters. Text in Hindi letters has English words in it, but never "hai" or "ko" in English letters, so it stays.
    public static func evened(_ text: String) -> String {
        guard missing(in: text) else { return text }
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        guard words.intersection(small).count > 1 else { return text }
        // Hindi has no capital letters, so a sentence that was in it begins with a small one
        var startsSentence = text.first { $0.isLetter }?.isUppercase == true
        let isPolite = startsSentence
        return String(spellOut(text).map { letter -> Character in
            defer { if letter.isLetter || letter.isNumber { startsSentence = false } else if isPolite, ".!?।\n".contains(letter) { startsSentence = true } }
            return startsSentence && letter.isLowercase ? Character(letter.uppercased()) : letter
        })
    }

    private static let small: Set = ["hai", "hain", "ka", "ki", "ke", "ko", "aur", "aap", "aapka", "aapke", "aapki", "tum", "tumhara", "mein", "nahi", "kya", "bahut", "din", "bhi", "raho",
                                     "cha", "chha", "ra", "lai", "timi", "timro", "tapai", "tapaiko", "malai", "mero", "hos", "huncha", "pani", "ma"]
}
