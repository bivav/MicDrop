import Foundation

/// What a press of the star does to the message: one step further with every press.
public enum Rewrite: CaseIterable, Sendable {
    case polish, shorter

    public var system: String {
        switch self {
        case .polish: PolishPrompt.system
        case .shorter: Prompts.shorter
        }
    }

    public enum Verdict: Equatable, Sendable {
        case good
        /// It came back as it was, or no shorter: there is no next step.
        case noFurther
        /// It can't be a rewrite: an answer to the message, or a number or a link is gone.
        case refused
    }

    public func verdict(original: String, answer: String) -> Verdict {
        let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return .refused }
        guard answer != original else { return .noFurther }
        let a = Double(original.count), b = Double(answer.count)
        switch self {
        case .polish:
            return PolishPrompt.isPlausible(original: original, polished: answer) ? .good : .refused
        case .shorter:
            guard b < a else { return .noFurther }
            return b >= 0.12 * a && PolishPrompt.keepsFacts(original, answer) ? .good : .refused
        }
    }
}
