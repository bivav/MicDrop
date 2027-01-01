import Foundation

/// Hindi letters to English ones the way people text: "मैं नहीं आ पाऊँगा" is "main nahi aa paunga". By rules, at once and
/// without the internet, for the words that are typed live. After a tap the AI writes them, which also knows names. Nepali
/// has the same letters but its own rules: `Nepali`.
public enum Hinglish {
    private struct Sound { var consonant = "", vowel = "", nasal = false, silent = false }

    static let consonants: [Character: String] = [
        "क": "k", "ख": "kh", "ग": "g", "घ": "gh", "ङ": "n", "च": "ch", "छ": "chh", "ज": "j", "झ": "jh", "ञ": "n",
        "ट": "t", "ठ": "th", "ड": "d", "ढ": "dh", "ण": "n", "त": "t", "थ": "th", "द": "d", "ध": "dh", "न": "n",
        "प": "p", "फ": "ph", "ब": "b", "भ": "bh", "म": "m", "य": "y", "र": "r", "ल": "l", "ळ": "l", "व": "v",
        "श": "sh", "ष": "sh", "स": "s", "ह": "h"]
    private static let dotted = ["j": "z", "ph": "f", "k": "q"]
    /// "A", "I" and "U" are the long ones, "@" the "a" that every consonant has by itself.
    private static let signs: [Character: String] = [
        "ा": "A", "ि": "i", "ी": "I", "ु": "u", "ू": "U", "ृ": "ri", "े": "e", "ै": "ai", "ो": "o", "ौ": "au", "ॉ": "o", "ॅ": "e", "्": ""]
    private static let vowels: [Character: String] = [
        "अ": "a", "आ": "A", "इ": "i", "ई": "I", "उ": "u", "ऊ": "U", "ऋ": "ri", "ए": "e", "ऐ": "ai", "ओ": "o", "औ": "au", "ऑ": "o", "ऍ": "e"]

    /// Where people write something else than what the rules give.
    private static let usual = Nepali.pairs(DevanagariData.hindiUsual)

    /// English words, for when they are heard in Hindi or Nepali letters.
    static let english = Nepali.pairs(DevanagariData.englishWords)

    static func knows(_ word: String) -> Bool { usual[word] != nil || english[word] != nil }

    public static func write(_ text: String) -> String {
        var parts = [(text: "", isWord: false)]
        func add(_ scalar: Unicode.Scalar, isWord: Bool) {
            if parts[parts.count - 1].isWord != isWord { parts.append(("", isWord)) }
            parts[parts.count - 1].text.unicodeScalars.append(scalar)
        }
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0x0964, 0x0965: add(".", isWord: false)
            case 0x0966...0x096F: add(Unicode.Scalar(scalar.value - 0x0966 + 0x30)!, isWord: false)
            case 0x0900...0x097F: add(scalar, isWord: true)
            case 0x200C, 0x200D: continue
            default: add(scalar, isWord: false)
            }
        }
        let isNepali = Nepali.choose(from: parts.filter(\.isWord).map(\.text))
        return parts.map { part in
            !part.isWord ? part.text : isNepali(part.text) ? Nepali.spell(part.text) : spell(part.text)
        }.joined().precomposedStringWithCanonicalMapping
    }

    private static func spell(_ word: String) -> String {
        if let known = usual[word] ?? english[word] { return known }
        var sounds: [Sound] = []
        for scalar in word.unicodeScalars {
            let letter = Character(scalar)
            if let consonant = consonants[letter] { sounds.append(Sound(consonant: consonant, vowel: "@")) }
            else if let vowel = vowels[letter] { sounds.append(Sound(vowel: vowel)) }
            else if let last = sounds.indices.last {
                if let sign = signs[letter] { sounds[last].vowel = sign }
                else if letter == "ं" || letter == "ँ" { sounds[last].nasal = true }
                else if letter == "़" { sounds[last].consonant = dotted[sounds[last].consonant] ?? sounds[last].consonant }
            }
        }
        // The "a" that is written but not said: at the end, and between two others that are
        for i in sounds.indices.dropFirst().reversed() where sounds[i].vowel == "@" && !sounds[i].nasal {
            let cluster = sounds[i - 1].vowel.isEmpty
            if i == sounds.count - 1 { sounds[i].silent = !(cluster && ["y", "r", "v"].contains(sounds[i].consonant)) }
            else { sounds[i].silent = !cluster && !sounds[i + 1].consonant.isEmpty && !sounds[i + 1].vowel.isEmpty && !sounds[i + 1].silent }
        }
        let spoken = sounds.filter { !$0.vowel.isEmpty && !$0.silent }.count
        let closed = sounds.last.map { $0.silent || $0.vowel.isEmpty || $0.nasal } ?? false
        var result = ""
        for (i, sound) in sounds.enumerated() {
            let last = i == sounds.count - 1, before = i > 0 && sound.consonant.isEmpty ? sounds[i - 1].vowel : ""
            if sound.consonant == "v", i == 0, ["A", "o"].contains(sound.vowel) { result += "w" } else { result += sound.consonant }
            if sound.silent { continue }
            // One long vowel in a closed word: baat, theek, door
            let long = spoken == 1 && closed
            switch sound.vowel {
            case "@": result += "a"
            case "A": result += long || i == 0 && sound.consonant.isEmpty ? "aa" : "a"
            case "I": result += long ? "ee" : before == "@" ? "yi" : "i"
            case "U": result += long ? "oo" : "u"
            case "e": result += (["@", "A", "i", "I"].contains(before) ? "ye" : last && sound.nasal ? "ei" : "e")
            default: result += sound.vowel
            }
            if sound.nasal { result += !last && ["p", "ph", "b", "bh", "m"].contains(sounds[i + 1].consonant) ? "m" : "n" }
        }
        result = result.replacingOccurrences(of: "chchh", with: "cch").replacingOccurrences(of: "jn", with: "gy")
        return result.hasSuffix("chh") ? String(result.dropLast()) : result
    }
}
