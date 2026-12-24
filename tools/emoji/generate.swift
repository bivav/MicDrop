// Writes shared/data/emoji-names.txt and shared/data/emoji.json: every emoji by category, in Apple's order.
// Run on a Mac from the top folder: swift tools/emoji/generate.swift && shared/generate
// It reads macOS's private emoji framework, so it is a development tool only; the app ships just the list.
import Foundation

for f in ["EmojiFoundation", "CoreEmoji"] { dlopen("/System/Library/PrivateFrameworks/\(f).framework/\(f)", RTLD_NOW) }
let category = NSClassFromString("EMFEmojiCategory")! as AnyObject
let Token = NSClassFromString("EMFEmojiToken")! as! NSObject.Type

func list(_ name: String) -> [String] {
    category.perform(NSSelectorFromString(name))?.takeUnretainedValue() as? [String] ?? []
}

/// The same rule as `EmojiTone.apply`; Apple's variants are the reference it is checked against.
func medium(_ e: String) -> String {
    var out = String.UnicodeScalarView(), first = true, skipSelector = false
    for s in e.unicodeScalars {
        defer { first = false }
        if skipSelector, s.value == 0xFE0F { skipSelector = false; continue }
        skipSelector = false
        out.append(s)
        if s.properties.isEmojiModifierBase, first || s.value != 0x1F91D {
            out.append(Unicode.Scalar(0x1F3FD)!)
            skipSelector = true
        }
    }
    return String(out)
}

func appleVariants(_ e: String) -> [String] {
    let token = Token.perform(NSSelectorFromString("alloc")).takeUnretainedValue()
        .perform(NSSelectorFromString("initWithString:localeIdentifier:"), with: e, with: "en_US")
        .takeUnretainedValue() as! NSObject
    guard token.value(forKey: "supportsSkinToneVariants") as? Bool == true else { return [] }
    let variants = token.perform(NSSelectorFromString("skinToneVariants"))?.takeUnretainedValue() as? [NSObject] ?? []
    return variants.compactMap { $0.value(forKey: "string") as? String }
}

func same(_ a: String, _ b: String) -> Bool {
    a.unicodeScalars.filter { $0.value != 0xFE0F }.elementsEqual(b.unicodeScalars.filter { $0.value != 0xFE0F })
}

let codes = category.perform(NSSelectorFromString("flagEmojiCountryCodesCommon"))?.takeUnretainedValue() as? [String] ?? []
let special = list("FlagsEmoji")
let countryFlags = codes.compactMap { code -> String? in
    let scalars = code.uppercased().unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }
    return scalars.count == 2 ? String(String.UnicodeScalarView(scalars)) : nil
}
/// England, Scotland, Wales: tag sequences, not country codes.
let regions = ["gbeng", "gbsct", "gbwls"].map { tag in
    String(String.UnicodeScalarView([Unicode.Scalar(0x1F3F4)!]
        + tag.unicodeScalars.map { Unicode.Scalar(0xE0000 + $0.value)! } + [Unicode.Scalar(0xE007F)!]))
}
let categories: [(String, [String])] = [
    ("people", list("PeopleEmoji")), ("nature", list("NatureEmoji")), ("food", list("FoodAndDrinkEmoji")),
    ("activity", list("ActivityEmoji")), ("travel", list("TravelAndPlacesEmoji")), ("objects", list("ObjectsEmoji")),
    ("symbols", list("SymbolsEmoji")),
    ("flags", special + countryFlags.filter { !special.contains($0) } + regions),
]

var fixed: [String] = []
for e in categories.flatMap(\.1) where !same(medium(e), e) {
    if !appleVariants(e).contains(where: { same($0, medium(e)) }) { fixed.append(e) }
}
let missed = categories.flatMap(\.1).filter { same(medium($0), $0) && !appleVariants($0).isEmpty }

/// 24 to a line, so a change is easy to see.
func lines(_ items: [String]) -> [String] {
    stride(from: 0, to: items.count, by: 24).map { items[$0..<min($0 + 24, items.count)].joined(separator: " ") }
}
var out: [String] = []
for (name, items) in categories {
    precondition(items.count > 50 && Set(items).count == items.count, "bad \(name): \(items.count)")
    out.append("  \"\(name)\": [\n" + lines(items).map { "    \"\($0)\"" }.joined(separator: ",\n") + "\n  ]")
}
// Have a skin-tone base scalar, but Apple offers no single-tone version of them.
out.append("  \"withoutTones\": [\n    \"\(fixed.joined(separator: " "))\"\n  ]")
// Every scalar that takes a tone, in code point order.
let bases = Set(categories.flatMap(\.1).flatMap(\.unicodeScalars).filter(\.properties.isEmojiModifierBase)).sorted()
out.append("  \"toneBases\": [\n    \"\(String(String.UnicodeScalarView(bases)))\"\n  ]")
try ("{\n" + out.joined(separator: ",\n") + "\n}\n").write(toFile: "shared/data/emoji.json", atomically: true, encoding: .utf8)
print(categories.map { "\($0.0) \($0.1.count)" }.joined(separator: ", "))
print("without tones:", fixed, "missed by the rule:", missed)

// MARK: - Names, for search

/// Lowercased and without accents; "heart-shaped" is two words.
func words(in text: String) -> [String] {
    var text = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    text.removeAll { $0 == "'" || $0 == "’" }
    return text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
}
/// What to call the parts whose Unicode name isn't what people say.
let partNames: [UInt32: [String]] = [
    0x1F9D1: ["person"], 0x1F468: ["man"], 0x1F469: ["woman"],
    0x2640: ["woman", "female"], 0x2642: ["man", "male"],
    0x1F9B0: ["red", "hair", "ginger"], 0x1F9B1: ["curly", "hair"], 0x1F9B2: ["bald"], 0x1F9B3: ["white", "hair"],
    0x200D: [], 0xFE0F: [], 0x20E3: [],
]
let britishFlags = ["gbeng": "England", "gbsct": "Scotland", "gbwls": "Wales"]
let english = Locale(identifier: "en_US")

/// The words of an emoji's name; for one joined from several (🧑‍🍳), of all its parts.
func name(of emoji: String) -> [String] {
    let scalars = emoji.unicodeScalars
    // Flags: two regional indicators spell a country code; Britain's nations are spelled in tag characters.
    let letters = scalars.compactMap { 0x1F1E6...0x1F1FF ~= $0.value ? Unicode.Scalar($0.value - 0x1F1E6 + 65) : nil }
    if letters.count == 2 {
        let code = String(String.UnicodeScalarView(letters))
        return words(in: english.localizedString(forRegionCode: code) ?? code) + ["flag"]
    }
    let tags = scalars.compactMap { 0xE0061...0xE007A ~= $0.value ? Unicode.Scalar($0.value - 0xE0000) : nil }
    if !tags.isEmpty {
        return words(in: britishFlags[String(String.UnicodeScalarView(tags))] ?? "") + ["flag"]
    }
    let isGendered = scalars.contains { $0.value == 0x2640 || $0.value == 0x2642 }
    var name: [String] = []
    for scalar in scalars {
        var part = partNames[scalar.value] ?? words(in: scalar.properties.name ?? "")
        // Old symbols are "black" or "white" for filled or outlined: ❤️ is "heavy black heart".
        if scalar.value < 0x10000 || part.last == "index" { part.removeAll { ["black", "white", "heavy"].contains($0) } }
        // 👳‍♀️ is "man with turban" and a female sign.
        if isGendered, scalar.value > 0x10000 { part.removeAll { $0 == "man" || $0 == "woman" } }
        for word in part where !name.contains(word) { name.append(word) }
    }
    return name
}

try (categories.flatMap(\.1).map { ([$0] + name(of: $0)).joined(separator: " ") }.joined(separator: "\n") + "\n")
    .write(toFile: "shared/data/emoji-names.txt", atomically: true, encoding: .utf8)
