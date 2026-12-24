import Foundation

public enum APIKeyFormat {
    /// Trims whitespace/newlines; returns nil unless the key starts with "sk-" and is at least 20 characters.
    public static func normalized(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("sk-"), trimmed.count >= 20 else { return nil }
        return trimmed
    }

    /// "sk-…" followed by the last four characters.
    public static func masked(_ key: String) -> String {
        "sk-…" + key.suffix(4)
    }
}
