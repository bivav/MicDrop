// Writes shared/data/emoji.json: every emoji by category, in Apple's order.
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
try ("{\n" + out.joined(separator: ",\n") + "\n}\n").write(toFile: "shared/data/emoji.json", atomically: true, encoding: .utf8)
print(categories.map { "\($0.0) \($0.1.count)" }.joined(separator: ", "))
print("without tones:", fixed, "missed by the rule:", missed)
