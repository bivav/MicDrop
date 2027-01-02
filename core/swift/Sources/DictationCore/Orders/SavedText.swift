import Foundation

/// What a favourite of the clipboard is, so that "enter my address" finds it without a name. Found on the phone, by the rules in
/// `shared/features/orders.md`.
public enum SavedKind: String, CaseIterable, Sendable {
    case address, phone, email, link, upi, bank, pan, gst

    /// Longer ones, and those with more in them than one thing, are none.
    static let longest = 300

    public var title: String {
        switch self {
        case .address: Strings.Clipboard.address
        case .phone: Strings.Clipboard.phone
        case .email: Strings.Clipboard.email
        case .link: Strings.Clipboard.link
        case .upi: Strings.Clipboard.upi
        case .bank: Strings.Clipboard.bank
        case .pan: Strings.Clipboard.pan
        case .gst: Strings.Clipboard.gst
        }
    }

    public static func of(_ text: String) -> SavedKind? {
        guard text.utf16.count <= longest else { return nil }
        let whole = text.trimmingCharacters(in: .whitespacesAndNewlines), text = whole.replacing(/^\p{L}[\p{L}\p{M} -]{1,29}:\s+/, with: "") // "Email: …"
        guard !text.isEmpty else { return nil }
        if text.wholeMatch(of: /[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9]Z[A-Z0-9]/) != nil { return .gst }
        if text.wholeMatch(of: /[A-Z]{5}[0-9]{4}[A-Z]/) != nil { return .pan }
        if text.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) != nil { return .email }
        if text.wholeMatch(of: /[A-Za-z0-9._\-]{2,}@[A-Za-z]{2,}/) != nil { return .upi }
        if text.wholeMatch(of: /(?i)(?:https?:\/\/|www\.)[^\s.]+\.\S+/) != nil { return .link }
        if text.wholeMatch(of: /\+?[0-9][0-9 ()\-.]*/) != nil { return (text.hasPrefix("+") ? 7...15 : 9...15).contains(text.filter(\.isNumber).count) ? .phone : nil }
        if text.contains(/\b[A-Z]{4}0[A-Z0-9]{6}\b/) || text.contains(/(?i)\b(?:account|a\/c)\b[^0-9]{0,20}[0-9][0-9 ]{7,}/) { return .bank }
        return AddressText.isOne(whole) || AddressText.isOne(text) || isFound(text) ? .address : nil
    }

    // MARK: - Addresses

    /// Apple's own, which works without a connection. Safe on any thread.
    nonisolated(unsafe) private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue)

    private static func isFound(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return detector?.firstMatch(in: text, range: range).map { $0.range.length * 10 >= range.length * 6 } == true
    }

    /// "Home address": what a text is called that was asked for in these words.
    func name(_ about: [String]) -> String {
        guard !about.isEmpty else { return SpokenOrder.capitalized(lowercaseTitle) }
        return SpokenOrder.capitalized(about.joined(separator: " ") + " " + lowercaseTitle)
    }

    private var lowercaseTitle: String { title.split(separator: " ").map { $0 == $0.uppercased() ? String($0) : $0.lowercased() }.joined(separator: " ") }

    // MARK: - Said

    /// As it is called in an order. "email" comes before "address": an email address is an email.
    static func said(in words: [String]) -> (kind: SavedKind, place: Int)? {
        for kind in [SavedKind.email, .upi, .bank, .pan, .gst, .phone, .link, .address] {
            if let place = words.firstIndex(where: { called[kind]?.contains($0) == true }) { return (kind, place) }
        }
        return nil
    }

    private static let called: [SavedKind: Set<String>] = [
        .address: ["address", "adress", "pata", "thegana", "पता", "ठेगाना", "एड्रेस"],
        .phone: ["phone", "mobile", "cell", "whatsapp", "contact", "फोन", "फ़ोन", "मोबाइल"],
        .email: ["email", "mail", "gmail", "ईमेल", "इमेल"], .link: ["link", "website", "site", "url", "लिंक"],
        .upi: ["upi", "vpa"], .bank: ["bank", "account", "ifsc", "बैंक"], .pan: ["pan"], .gst: ["gst", "gstin"],
    ]
}

/// A favourite, as an order can ask for it.
public struct SavedText: Equatable, Sendable {
    public let id: UUID
    public let name: String?
    public let kind: SavedKind?
    /// The words at its start, in their order and not, and all of them without spaces.
    let start: [String], words: Set<String>, run: String

    public init(_ clip: Clip) {
        let start = ClipList.nameWords(String(clip.text.prefix(SavedKind.longest)))
        (id, name) = (clip.id, clip.name)
        kind = SavedKind.of(clip.text) ?? clip.name.flatMap { SavedKind.said(in: ClipList.nameWords($0))?.kind }
        (self.start, words, run) = (start, Set(start), start.joined())
    }

    /// What OpenAI is told about it, when the order isn't clear on the phone: its name, or what it is. Never the text.
    public var label: String? { name ?? kind?.title }

    public static func labels(_ texts: [SavedText]) -> [String] { Set(texts.compactMap(\.label)).sorted() }

    /// Neither its text nor a name says what it is.
    public var isUnknown: Bool { kind == nil && name == nil }

    /// "my LinkedIn", "my Wi-Fi": said about a text that has these words in it.
    func has(_ said: [String]) -> Bool {
        let name = name.map(ClipList.nameWords) ?? []
        return !said.isEmpty && (said.allSatisfy { words.contains($0) || name.contains($0) } || said.joined().count > 3 && run.contains(said.joined()))
    }
}
