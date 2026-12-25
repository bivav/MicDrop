import Foundation

/// Everything is typed in English letters, whatever language was spoken.
enum EnglishLetters {
    /// True when there is a letter of another script in it, such as हिंदी. Emojis, symbols and é are fine.
    static func missing(in text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x24F && !(0x1E00...0x1EFF).contains($0.value) }
    }

    /// Without the internet: Hindi as people text it (`Hinglish`), other scripts letter by letter, which is only readable.
    static func spellOut(_ text: String) -> String {
        guard missing(in: text) else { return text }
        let text = Hinglish.write(text)
        guard missing(in: text) else { return text }
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
    }
}
