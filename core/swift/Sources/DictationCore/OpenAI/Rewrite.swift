import Foundation

/// What an option of the row does to the message. Polish goes one step further with every press.
public enum Rewrite: CaseIterable, Sendable {
    case polish, balanced

    /// `isSpoken`: the message is as it was said, not written yet. `script`: what the dictation in it was asked to be in.
    public func prompt(isSpoken: Bool = false, script: OutputScript? = nil) -> String {
        let language = switch script {
        case nil, .romanized: Prompts.rewriteRomanized
        case .nepali?, .hindi?: CleanupPrompt.scriptRules(script ?? .romanized)
        }
        return (self == .polish ? Prompts.polish : Prompts.balanced)
            .replacingOccurrences(of: "{language}", with: isSpoken ? Prompts.rewriteSpoken + "\n\n" + language : language)
    }

    public enum Verdict: Equatable, Sendable {
        case good
        /// It came back as it was: there is no next step.
        case noFurther
        /// It can't be a rewrite: an answer to the message, or a number or a link is gone.
        case refused
    }

    /// What was said can take a number or a link back, so `isSpoken` words don't have to keep every one.
    public func verdict(original: String, answer: String, isSpoken: Bool = false) -> Verdict {
        let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return .refused }
        guard answer != original else { return .noFurther }
        let a = Double(original.count), b = Double(answer.count)
        let isPlausible = isSpoken ? b >= 0.12 * a && b <= PolishPrompt.longest(a) : PolishPrompt.isPlausible(original: original, polished: answer)
        return isPlausible ? .good : .refused
    }
}
