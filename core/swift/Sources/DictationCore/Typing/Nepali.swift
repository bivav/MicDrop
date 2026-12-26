import Foundation

/// Nepali letters to English ones the way people text: "हुन्छ, म भोलि आउँछु" is "huncha, ma bholi aauchu". It shares its letters
/// with Hindi, but not the rules: a verb keeps its last "a", छ is "ch", and "को" or "मा" is joined to the word before it.
enum Nepali {
    // MARK: Which language is it?

    /// Words and endings that only one of the two languages has. "के", "को" and "आज" are in both.
    private static let words = set("""
        छ छु छन् छौ छौं छौँ छस् छैन छैनन् छैनौ छिन् म तँ तिमी तपाईं तपाई तपाईँ हामी उनी यो त्यो यी ती पनि अनि तर किन कसरी कस्तो यस्तो त्यस्तो जस्तो भयो भए गयो थियो थिए
        थिइन् हुन् होइन हैन मेरो तिम्रो हाम्रो तेरो आफ्नो अहिले कहिले भोलि हिजो राम्रो नराम्रो धेरै अलि सबै लागि मलाई मैले उनले उनलाई उसले उसलाई यसले कसले कसलाई त्यसले त्यसैले सँग बाट सम्म भन्दा र नि त ल कति केही कोही कुरा मान्छे छिन पर्ख हजुर ठूलो ठुलो सानो
        """)
    private static let hindi = set("""
        है हैं हूँ हूं था थी थे थीं का की में से पर ने नहीं और यह वह ये वो मैं तू तुम आप हम क्या क्यों कैसे कैसा कैसी कब कौन कर करो करना रहा रही रहे गया गयी गई गए होगा होगी चाहिए अच्छा बहुत अभी
        कुछ कोई मुझे तुझे तुम्हें हमें उसे इसे मेरा मेरी तेरा तेरी हमारा तुम्हारा आपका अपना लिए साथ भी तो जो बात यार कल परसों
        """)
    private static let endings = list("न्छ र्छ ँछ ं्छ क्छ ग्छ ख्छ प्छ त्छ ल्छ स्छ ड्छ ेछ एछ ्छु ँछु ्छन् ँछन् ्छौ ँछौ ्छौं ँछौं ्छस् ्दै ँदै ँदैन ्दैन ्यो ियो ्यौं ्यौँ ेको एको हरू हरु हरूलाई हरुलाई सँग बाट ्नु ्ने उनु उने होस् होला एर")

    /// Whether this one word can only be Nepali.
    static func isCertain(_ word: String) -> Bool {
        if words.contains(word) { return true }
        if hindi.contains(word) || Hinglish.english[word] != nil || ends(word, "डियो") { return false } // रेडियो
        return endings.contains { ends(word, $0) } || split(word).map { words.contains($0.before) } ?? false // हामीले, तिमीमा
            || ends(word, "ेर") && word.unicodeScalars.count > 3 // गरेर, but not the Hindi देर
    }

    /// Which of these words are Nepali: all of them or none, whichever language has more. When that can't be told, only those
    /// that are certain.
    static func choose(from said: [String]) -> (String) -> Bool {
        let nepali = said.filter(isCertain).count, others = said.filter(hindi.contains).count
        if nepali == others { return isCertain }
        return { _ in nepali > others }
    }

    // MARK: How it is written

    /// Where people write something else than what the rules give, and where the last "a" stays or goes against them.
    private static let usual = pairs("""
        के k, संग sanga, सँग sanga, अब aba, आज aaja, तर tara, किन kina, तिर tira, बाट bata, भित्र bhitra, बाहिर bahira, अझ ajha, बिहान bihana, गर gara, भन bhana, सुन suna, हेर hera, जान jana,
        खान khana, लिन lina, हुन huna, दुख dukha, दुःख dukha, सुख sukha, पाँच paach, साँझ sanjh, महँगो mahango, ख्याल khyal, हालखबर halkhabar, धन्यवाद dhanyabad, एकदम ekdam, वटा wata, वाह wah, आमा aama, हरेक harek, मनपर्छ manparcha, मनपर्यो manparyo, मनपर्ने manparne,
        नेपाल Nepal, नेपाली Nepali, काठमाडौं Kathmandu, काठमाडौँ Kathmandu, काठमान्डु Kathmandu, पोखरा Pokhara, सरकार sarkar, दरबार darbar, राजनीति rajniti, कमजोर kamjor, जानकारी jankari, परिवार pariwar,
        ट्रेन train, बैंक bank, बैङ्क bank, चैन chain, शेर sher, फिल्म film, पार्क park, ट्राफिक traffic, मोबाइल mobile, कम्प्युटर computer, अफिस office, स्कुल school, कलेज college, मिनेट minute, फेसबुक Facebook, इन्टरनेट internet, म्यासेज message, मिटिङ meeting, मिटिंग meeting, भिडियो video,
        गुगल Google, ट्याक्सी taxi, होटल hotel, डाक्टर doctor, पेमेन्ट payment, प्रोजेक्ट project, इमेल email, एप app, इभेन्ट event, टिम team, प्लान plan
        """)

    /// Joined to a word. The word before them ends as if it stood alone: घर is "ghar", so घरमा is "gharma".
    private static let joined = pairs("""
        हरूलाई harulai, हरुलाई harulai, भन्दा bhanda, सम्म samma, लाई lai, हरू haru, हरु haru, सँग sanga, संग sanga, बाट bata, तिर tira, पछि pachi, अघि aghi, भित्र bhitra, मात्र matra, चाहिँ chahi, को ko, का ka,
        की ki, ले le, मा ma, मै mai, कै kai
        """).sorted { $0.key.unicodeScalars.count > $1.key.unicodeScalars.count }

    private static let consonants: [Character: String] = Hinglish.consonants.merging(["छ": "ch", "फ": "f", "व": "w"]) { $1 }
    private static let signs: [Character: String] = [
        "ा": "a", "ि": "i", "ी": "i", "ु": "u", "ू": "u", "ृ": "ri", "े": "e", "ै": "ai", "ो": "o", "ौ": "au", "ॉ": "o", "ॅ": "e", "्": ""]
    private static let vowels: [Character: String] = [
        "अ": "a", "आ": "a", "इ": "i", "ई": "i", "उ": "u", "ऊ": "u", "ऋ": "ri", "ए": "e", "ऐ": "ai", "ओ": "o", "औ": "au", "ऑ": "o", "ऍ": "e"]

    static func spell(_ word: String) -> String {
        if let known = usual[word] ?? Hinglish.english[word] { return known }
        if let (before, letters) = split(word) { return spell(before) + letters }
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
    private static func pairs(_ text: String) -> [String: String] {
        text.split(separator: ",").reduce(into: [:]) { all, pair in
            let two = list(String(pair))
            if two.count == 2 { all[two[0]] = two[1] }
        }
    }
}
