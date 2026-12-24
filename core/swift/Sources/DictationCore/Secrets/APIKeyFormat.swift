import Foundation

public enum APIKeyFormat {
    /// Trims whitespace/newlines; returns nil unless the key starts with "sk-" has at least 20 characters,
    /// and all of them can be sent in a header: a stray invisible one would only fail later.
    public static func normalized(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("sk-"), trimmed.count >= 20,
              trimmed.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { return nil }
        return trimmed
    }

    /// "sk-…" followed by the last four characters.
    public static func masked(_ key: String) -> String {
        "sk-…" + key.suffix(4)
    }
}
