import Foundation

/// Whether a text is an address, as people write them in India, Nepal and elsewhere. Apple's own detector misses many of them.
enum AddressText {
    static func isOne(_ text: String) -> Bool {
        guard text.contains(where: \.isLetter), !text.contains(where: { "?!%".contains($0) }), !text.contains(/(?i)[0-9] ?[ap]\.?m\b/) else { return false }
        // "My address is …", "Home address: …" say it themselves
        if let label = text.prefixMatch(of: /(?i)(?:(?:my|our|home|house|office|work|current|permanent|full|delivery|shipping|postal) +)*address(?: +is\b|\s*[:\-–\n]|(?= *[0-9#]))\s*/) {
            return text[label.range.upperBound...].contains(where: \.isLetter)
        }
        let text = text.replacing(/^(?i)(?:my |our )?(?:home|office|work|shop)\b[\s:,\-–]+/, with: "", maxReplacements: 1)
        let words = ClipList.nameWords(text), parts = text.split { $0 == "," || $0.isNewline }
        guard !words.contains(where: sentence.contains) else { return false }

        // "88 Example Way, Seattle": everyday words, so only after a number and a name, with a town behind them
        let way = text.contains(/\b[0-9]+[A-Za-z]?(?:[\/\-][0-9]+)? (?:\p{Lu}[\p{L}'’.]* ){1,4}(?:Drive|Dr|Court|Ct|Close|Square|Sq|Terrace|Boulevard|Blvd|Place|Pl|Way|Crescent|Loop|Parkway|Pkwy|Circle|Highway|Hwy|Gardens|Layout|Cross)\.?\s*[,\n]\s*\p{Lu}/)
        let places = Set(words.filter { word in streets.contains(word) || ["straße", "strasse", "gasse"].contains { word.hasSuffix($0) } }).count + (way ? 1 : 0)
        let areas = Set(words.filter { word in regions.contains(word) || word.count > 5 && endings.contains { word.hasSuffix($0) } }).count
        let near = Set(words.filter(besides.contains)).count
        // "141401", "Lalitpur 44700", "75001 Paris", and "Baneshwor-10"
        let codes = (text.contains(/\b[1-9][0-9]{2} ?[0-9]{3}\b/) || text.contains(/\b\p{Lu}\p{L}+[ \-–]+[0-9]{5}\b|\b[0-9]{5} \p{Lu}\p{L}+/) ? 1 : 0)
            + (text.contains(/\b\p{L}{3,}-[0-9]{1,2}\b/) ? 1 : 0)
        // It begins with the number of a house
        let isHouse = words.first.map(houses.contains) == true && text.contains(where: \.isNumber)
        let isNumber = text.prefixMatch(of: /#? ?(?:\p{Lu}-?)?[0-9]+/) != nil, isAlone = text.prefixMatch(of: /#? ?(?:\p{Lu}-?)?[0-9]+ *,/) != nil
        let clues = places + areas + near + codes
        if isHouse { return clues > 0 }
        if isNumber { return places > 0 || near > 1 || codes > 0 && areas > 0 || isAlone && near > 0 && areas > 0 }
        return places > 0 ? clues > 1 : codes > 0 && clues > 1 && parts.count > 1
    }

    private static let streets: Set = [
        "street", "st", "road", "rd", "lane", "avenue", "ave", "marg", "gali", "galli", "nagar", "colony", "mohalla", "society", "sector", "sec", "apartment", "apartments", "ward", "tole", "chowk",
        "vihar", "enclave", "residency", "heights", "towers", "bazar", "bazaar", "bagh", "kunj", "basti", "extension", "extn", "estate", "vpo", "village", "vill", "tehsil", "teh", "distt", "district", "dist",
        "rue", "calle", "via", "avenida", "platz", "weg",
        "मार्ग", "गली", "नगर", "रोड", "सेक्टर", "कॉलोनी", "मोहल्ला", "वार्ड", "वडा", "टोल", "चोक", "चौक", "गाँव", "गांव", "गाउँ", "तहसील", "जिला", "ज़िला", "जिल्ला",
    ]
    private static let besides: Set = ["near", "opp", "opposite", "behind", "floor", "block", "phase", "plot", "tower", "main", "market", "po", "pin", "pincode", "के", "पास"]
    private static let houses: Set = ["house", "h", "hno", "flat", "plot", "shop", "sco", "scf", "door", "room", "villa", "मकान", "फ्लैट", "घर"]
    private static let endings = ["nagar", "pur", "pura", "puram", "abad", "garh", "ganj", "नगर", "पुर", "गढ़"]
    private static let regions: Set = [
        "india", "nepal", "punjab", "haryana", "delhi", "himachal", "uttarakhand", "rajasthan", "gujarat", "maharashtra", "goa", "karnataka", "kerala", "telangana", "andhra", "odisha", "bihar", "jharkhand",
        "assam", "bengal", "kashmir", "jammu", "sikkim", "bagmati", "gandaki", "lumbini", "koshi", "madhesh", "karnali", "mumbai", "pune", "kolkata", "chennai", "bengaluru", "bangalore", "noida", "gurugram",
        "gurgaon", "lucknow", "indore", "bhopal", "patna", "ludhiana", "amritsar", "patiala", "mohali", "panchkula", "zirakpur", "shimla", "dehradun", "kathmandu", "pokhara", "butwal", "dharan",
        "भारत", "नेपाल", "पंजाब", "हरियाणा", "दिल्ली", "मुंबई", "काठमाडौं", "पोखरा",
    ]
    /// Somebody says something: it may be about a place, and is no address.
    private static let sentence: Set = [
        "i", "you", "we", "me", "is", "are", "was", "were", "will", "please", "call", "meet", "meeting", "take", "then", "see", "send", "let", "thanks", "thank", "order", "starts", "going", "come", "reach",
        "moved", "today", "tomorrow", "tickets", "hai", "hain", "cha", "chha", "है", "हैं", "छ",
    ]
}
