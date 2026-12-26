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
}
