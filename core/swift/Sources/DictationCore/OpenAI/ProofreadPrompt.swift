import Foundation

/// Prompt for "Fix typos": proofread text the user typed by hand, changing nothing but real mistakes.
public enum ProofreadPrompt {
    public static let system = Prompts.proofread

    public static func userMessage(for text: String) -> String {
        "<text>\n\(text)\n</text>"
    }

    /// True when `fixed` looks like a proofread of `original` rather than a rewrite or a reply:
    /// non-empty and of similar length.
    public static func isPlausible(original: String, fixed: String) -> Bool {
        let a = original.count, b = fixed.count
        guard b > 0 else { return false }
        return Double(b) >= Double(a) * 0.6 - 4 && Double(b) <= Double(a) * 1.4 + 8
    }
}
