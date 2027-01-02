import Foundation

/// "Mic drop, translate this into English", said to the iPhone's keyboard: what `Trigger` takes for an order, and what is done about it.
/// The rules are in `shared/features/orders.md`. The Mac has more orders, and rules of its own for them.
public enum SpokenOrder {
    /// What can be done without asking OpenAI.
    public enum Known: Equatable, Sendable {
        case undo, redo
        /// Only "mic drop" was said.
        case nothing
    }

    /// `heard`: the whole sentence. Nil when it isn't plainly one of them.
    public static func known(in heard: String) -> Known? {
        guard let order = Trigger.command(in: heard) else { return nil }
        let words = order.lowercased().filter { $0 != "-" }.split { !$0.isLetter && !$0.isNumber }
            .map(String.init).filter { !around.contains($0) }
        switch words.count {
        case 0: return .nothing
        case 1: return undo.contains(words[0]) ? .undo : redo.contains(words[0]) ? .redo : nil
        default: return nil
        }
    }

    private static let undo: Set = ["undo", "अनडू", "अनडु", "अंडू", "अन्डू", "अन्डु"]
    private static let redo: Set = ["redo", "रीडू", "रिडू", "रीडु", "रिडु"]
    /// Said with them, and changes nothing about what they mean. "karo", "gara": do it, in Hindi and Nepali.
    private static let around: Set = ["please", "can", "could", "you", "just", "now", "that", "this", "it", "the", "last", "change", "one", "thing",
                                      "karo", "kar", "do", "kardo", "karna", "gara", "gar", "garnu", "deu", "isko", "yo", "yaar",
                                      "करो", "कर", "दो", "करना", "गर", "गरा", "गर्नु", "इसको", "यो", "प्लीज"]

    /// Which of the favourites an order asks to type.
    public enum Found: Equatable, Sendable {
        case one(UUID)
        /// It could be more than one, another than the one there is, or one that nothing says what it is. The user picks, and it is called `name` from then on.
        case several(name: String?)
    }

    /// "Type my home address". Nil when it says anything more, or when there is no such favourite: that is for OpenAI.
    public static func saved(in heard: String, of texts: [SavedText]) -> Found? {
        guard let (words, wanted, isMine) = asked(in: heard) else { return nil }
        let types = words.contains(where: typing.contains)
        guard types || isMine else { return nil }
        let named = texts.filter { $0.name.map { isAsked(for: $0, words) } ?? false }
        if let longest = named.max(by: { ClipList.nameWords($0.name!).count < ClipList.nameWords($1.name!).count }) {
            // "Work 🏠" and "Work 💼" sound the same
            return named.contains { $0.id != longest.id && ClipList.soundsSame($0.name!, longest.name!) } ? .several(name: nil) : .one(longest.id)
        }

        func pick(_ fit: [SavedText], _ name: String? = nil) -> Found? { fit.count == 1 ? .one(fit[0].id) : fit.isEmpty ? nil : .several(name: name) }
        if let (kind, place) = SavedKind.said(in: wanted) {
            // "Address in English", "an email to Ram" are more than that
            guard wanted[(place + 1)...].allSatisfy({ after.contains($0) || SavedKind.said(in: [$0]) != nil }) else { return nil }
            return pick(kind, about: Array(wanted[..<place]))
        }
        let about = wanted.filter { !after.contains($0) }
        guard types, isMine else { return nil }
        if let found = pick(texts.filter { $0.has(about) }) { return found }
        return wanted.last.map(number.contains) == true && about.allSatisfy(plain.contains) ? pick(.phone, about: about) : nil

        func pick(_ kind: SavedKind, about: [String]) -> Found? {
            let fit = texts.filter { $0.kind == kind }, name = kind.name(about), isPlain = about.allSatisfy(plain.contains)
            guard !fit.isEmpty else {
                let unknown = texts.filter(\.isUnknown)
                if !about.isEmpty, let found = pick(unknown.filter { $0.start.starts(with: about) }, name) { return found } // "Home, the third door …"
                // "Write my email" may be one to write
                return types && isMine && kind != .email && !unknown.isEmpty ? .several(name: name) : nil
            }
            // Mum's number isn't "my phone number", and the one of the office isn't "my address". The user says so, with a tap
            guard !about.isEmpty else { return pick(fit.filter { !isElsewhere($0) }) ?? .several(name: fit.count == 1 ? name : nil) }
            if let found = pick(fit.filter { $0.has(about) }, name) { return found }
            // "home" says little: the only one there is, unless that is called something else
            return (isPlain ? pick(fit.filter { !isElsewhere($0, about) }, name) : nil) ?? (types && isMine ? .several(name: name) : nil)
        }
    }

    /// Its name or its text says that it is another than their own, or than the one at home. An email at work is still theirs.
    private static func isElsewhere(_ text: SavedText, _ about: [String] = []) -> Bool {
        let name = (text.name.map(ClipList.nameWords) ?? []).filter { $0.contains(where: \.isLetter) }
        guard name.allSatisfy({ isOwn($0) || after.contains($0) || SavedKind.said(in: [$0]) != nil }) else { return true }
        if name.contains(where: { $0 == "home" || homes.contains($0) }) { return false } // it may still be near a post office
        return (text.kind == .address || !about.isEmpty) && !text.words.isDisjoint(with: elsewhere)
    }

    private static func isOwn(_ word: String) -> Bool { plain.contains(word) || homes.contains(word) || mine.contains(word) }

    /// The same for what OpenAI answered to `heard`: one of the names it was told. Nil when it is none of them.
    public static func saved(called name: String, in heard: String, of texts: [SavedText]) -> Found? {
        let meant = texts.filter { $0.label.map { ClipList.soundsSame($0, name) } == true }
        guard let first = meant.first else { return nil }
        // OpenAI was only told "Address", and it may be the one of the office. Or they asked for "Dad's"
        return meant.count == 1 && (first.name != nil || !isElsewhere(first) && isAboutThem(heard)) ? .one(first.id) : .several(name: nil)
    }

    /// "Where I live", and not "Dad's number".
    private static func isAboutThem(_ heard: String) -> Bool {
        let owners = heard.lowercased().matches(of: /(\p{L}+)['’]s\b/).map { String($0.1) }
        return owners.allSatisfy(nobody.contains) && ClipList.nameWords(heard).contains { mine.contains($0) || them.contains($0) }
    }

    /// "Passport number": what a text is called that the user picks, when it was asked for as theirs and in a few words.
    public static func name(in heard: String) -> String? {
        guard let (words, wanted, isMine) = asked(in: heard), isMine, words.contains(where: typing.contains), (1...4).contains(wanted.count) else { return nil }
        return SavedKind.said(in: wanted).map { $0.kind.name(Array(wanted[..<$0.place])) } ?? capitalized(wanted.joined(separator: " "))
    }

    static func capitalized(_ name: String) -> String { name.prefix(1).uppercased() + name.dropFirst() }

    /// Its words, and those that say which text is meant.
    private static func asked(in heard: String) -> (words: [String], wanted: [String], isMine: Bool)? {
        guard let order = Trigger.command(in: heard) else { return nil }
        let words = ClipList.nameWords(order), isMine = words.contains(where: mine.contains)
        let wanted = words.filter { !typing.contains($0) && !beside.contains($0) && !mine.contains($0) && !(isMine && besideMine.contains($0)) }
        return (words, wanted.map { homes.contains($0) ? "home" : $0 }, isMine)
    }

    /// `name` and nothing else, apart from words that change nothing.
    private static func isAsked(for name: String, _ words: [String]) -> Bool {
        let name = ClipList.nameWords(name)
        return words.indices.contains { start in
            guard words[start...].starts(with: name) else { return false }
            let rest = words[..<start] + words[(start + name.count)...], isMine = rest.contains(where: mine.contains)
            return (isMine || rest.contains(where: typing.contains))
                && rest.allSatisfy { typing.contains($0) || beside.contains($0) || mine.contains($0) || isMine && besideMine.contains($0) }
        }
    }

    private static let typing: Set = ["enter", "type", "paste", "put", "insert", "add", "write", "fill", "likho", "likh", "dalo", "daalo", "dal", "daal", "lekha", "lekh",
                                      "hala", "haal", "लिखो", "लिख", "डालो", "डाल", "लेख", "लेखा", "हाल", "हाला"]
    /// Said with it, and changes nothing about which text is meant.
    private static let beside: Set = ["please", "can", "could", "you", "just", "now", "the", "this", "in", "into", "here", "down", "box", "field", "input", "text",
                                      "ka", "ko", "yahan", "yaha", "do", "deu", "karo", "kar", "yaar", "का", "को", "यहाँ", "यहां", "दो", "देऊ", "प्लीज"]

    /// Beside "my" these change nothing either. "At" is an "add" that was misheard.
    private static let besideMine: Set = ["to", "for", "me", "at", "chat", "message", "conversation", "okay", "ok", "hey"]
    private static let mine: Set = ["my", "our", "mera", "meri", "mere", "mero", "hamro", "hamara", "मेरा", "मेरी", "मेरे", "मेरो", "हाम्रो", "हमारा"]
    private static let them: Set = ["i", "me", "mine", "myself", "we", "us", "main", "mai", "mujhe", "mujhko", "hum", "hume", "ma", "malai", "hami", "hamilai",
                                    "मैं", "मुझे", "मुझको", "हम", "हमें", "म", "मलाई", "हामी", "हामीलाई"]
    /// "It's" belongs to nobody.
    private static let nobody: Set = ["it", "that", "this", "what", "where", "here", "there", "how", "let"]
    private static let number: Set = ["number", "no", "नंबर", "नम्बर"]
    /// After what it is: "email address", "UPI ID", "phone number".
    private static let after: Set = number.union(["address", "id", "details", "detail", "code", "card", "message", "reply", "note"])
    /// Before it, when there may be only one.
    private static let plain: Set = ["home", "own", "personal", "full", "whole", "complete", "current"]
    private static let homes: Set = ["house", "ghar", "घर"]
    private static let elsewhere: Set = ["office", "work", "shop"]

    /// What OpenAI makes of any other order.
    public enum Place: String, CaseIterable, Codable, Sendable {
        case replace, undo, redo, saved, notSaved = "not_saved", noText = "no_text", cannot, dictation
    }

    public struct Result: Equatable, Sendable {
        public let place: Place
        /// All that is in the box from now on, or with `.saved` the name of a saved text. Empty for the others.
        public let text: String

        public init(place: Place, text: String = "") {
            self.place = place
            self.text = text
        }
    }

    // MARK: - Asking

    static func user(_ heard: String, on text: String) -> String {
        "<order>\n\(heard)\n</order>\n" + (text.isEmpty ? "<no_text>The box is empty.</no_text>" : "<text>\n\(text)\n</text>")
    }

    /// `saved`: the names of the saved texts.
    static func system(writesIn: WritingLanguage?, names: [String] = [], saved: [String] = []) -> String {
        let language = writesIn.map { "\n\n" + Prompts.orderLanguage.replacingOccurrences(of: "{language}", with: $0.title) } ?? ""
        let order = SpokenNames.told(Prompts.order + language, names)
        return saved.isEmpty ? order : order + (order.hasSuffix("\n") ? "\n" : "\n\n") + Prompts.orderSaved + "\n" + saved.joined(separator: "\n")
    }

    /// How the choice of a saved text begins. Its name follows.
    private static let savedChoice = "saved: "
    /// OpenAI takes up to a thousand choices.
    private static let mostSaved = 200

    /// The form the answer has to have, in OpenAI's words. Each saved text is a choice of its own, so that it can't be none of them.
    struct Form: Encodable {
        struct Field: Encodable {
            let type = "string"
            var values: [String]?
            enum CodingKeys: String, CodingKey { case type, values = "enum" }
        }
        struct Schema: Encodable {
            let type = "object"
            let properties: [String: Field]
            let required = ["place", "text"]
            let additionalProperties = false
        }
        struct Named: Encodable {
            let name = "order"
            let strict = true
            let schema: Schema
        }
        let type = "json_schema"
        let form: Named
        enum CodingKeys: String, CodingKey { case type, form = "json_schema" }

        init(saved: [String] = []) {
            let places = Place.allCases.filter { $0 != .saved }.map(\.rawValue) + saved.prefix(mostSaved).map { savedChoice + $0 }
            form = Named(schema: Schema(properties: ["place": Field(values: places), "text": Field()]))
        }
    }

    /// Nil when it is no answer, or says to write nothing.
    static func result(in reply: String) -> Result? {
        struct Answer: Decodable { let place, text: String }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(reply.utf8)) else { return nil }
        if answer.place.hasPrefix(savedChoice) { return Result(place: .saved, text: String(answer.place.dropFirst(savedChoice.count))) }
        guard let place = Place(rawValue: answer.place), place != .saved else { return nil }
        guard place == .replace else { return Result(place: place) }
        let text = answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : Result(place: .replace, text: text)
    }
}
