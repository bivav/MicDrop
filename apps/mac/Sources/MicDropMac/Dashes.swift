import Foundation

/// No em dash is ever typed. The AI is told so too; this makes sure of it.
enum Dashes {
    static func removed(from text: String) -> String {
        guard text.contains(where: { "—―⸺⸻".contains($0) }) else { return text }
        let d = "[—―⸺⸻]+", gap = "[ \\t\u{00A0}\u{2009}\u{200A}\u{202F}]*"
        return [
            ("(?m)^(\(gap))\(d)\(gap)", "$1- "),              // a list, or a name under a quote
            ("(?<=\\d)\(gap)\(d)\(gap)(?=\\d)", "-"),          // 10-12
            ("\(gap)\(d)\(gap)(?=[.,;:!?…)\\]}])", ""),        // before other punctuation
            ("\(gap)\(d)\(gap)(?=\\n)", ","),                       // at the end of a line: "Thanks,"
            ("\(gap)\(d)\(gap)(?=[\"”’']?\(gap)$)", "..."),    // broken off at the end
            ("(?<=[.,;:!?…])\(gap)\(d)\(gap)", " "),           // after other punctuation
            ("(?<=[(\\[{“‘])\(gap)\(d)\(gap)", ""),
            ("\(gap)\(d)\(gap)", ", "),
        ].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: [.regularExpression]) }
            .replacingOccurrences(of: "—", with: "-")
    }
}
