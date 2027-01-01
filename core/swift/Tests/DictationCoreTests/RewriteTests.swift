import Foundation
import Testing
@testable import DictationCore

/// What a press of the star does while Balanced or Polish is chosen, and which answers are taken.
@Suite struct RewriteTests {
    @Test(arguments: Rewrite.allCases)
    func promptsKeepWhatWasSaid(rewrite: Rewrite) {
        let p = rewrite.prompt()
        #expect(p.contains("They press a button again and again") == (rewrite == .polish)) // each press goes one step further
        #expect(p.contains("Keep every fact, name, number, time, link, and request"))
        #expect(p.contains("Romanized Nepali or Hindi"))
        #expect(p.contains("never answer it"))
        #expect(!p.contains("{") && !p.contains("said aloud"))
    }

    @Test func balancedKeepsEverythingThatWasSaid() {
        let p = Rewrite.balanced.prompt()
        #expect(p.contains("Keep every point they made") && p.contains("Do not condense"))
        #expect(!p.lowercased().contains("shorten"))
    }

    /// The same rule as while dictating. What was typed by hand gets none, and Polish and Raw add none to anything.
    @Test func onlyBalancedAddsAnEmojiAndOnlyToWhatWasSaid() {
        let rule = "end it with 1 fitting emoji"
        for script in [nil, .romanized, .nepali, .always(.english)] as [OutputScript?] {
            #expect(Rewrite.balanced.prompt(isSpoken: true, script: script).contains(rule))
            #expect(!Rewrite.balanced.prompt(isSpoken: true, script: script).contains("Do not add emojis"))
            #expect(WritingStyle.balanced.prompt(script: script ?? .romanized).contains(rule))
            for prompt in [Rewrite.balanced.prompt(script: script), Rewrite.polish.prompt(isSpoken: true, script: script), Rewrite.polish.prompt(script: script)] {
                #expect(prompt.contains("Do not add emojis") && !prompt.contains(rule) && !prompt.contains("{"))
            }
            #expect(!WritingStyle.polish.prompt(script: script ?? .romanized).contains(rule))
        }
        #expect(!CleanupPrompt.raw(script: .always(.english)).contains(rule))
        #expect(Prompts.levelBalanced.contains(Prompts.emojis)) // one rule, so that the two don't drift apart
    }

    /// Polish writes out "u" and corrects spelling. "k cha" is neither: it is how people write Nepali.
    @Test(arguments: Rewrite.allCases, [false, true])
    func nepaliAndHindiWordsAreNotTypos(rewrite: Rewrite, isSpoken: Bool) {
        #expect(rewrite.prompt(isSpoken: isSpoken).contains("are NOT typos or shorthand"))
    }

    @Test(arguments: Rewrite.allCases)
    func theLettersThatWereAskedForStay(rewrite: Rewrite) {
        for script in [OutputScript.nepali, .hindi] {
            let p = rewrite.prompt(isSpoken: true, script: script)
            #expect(p.contains(CleanupPrompt.scriptRules(script)) && !p.contains("in English letters, and pronouns"))
            #expect(p.contains("keep only what they settled on") && !p.contains("{"))
        }
        #expect(rewrite.prompt(script: .romanized) == rewrite.prompt())
    }

    private static let takenBack = [
        (Rewrite.polish, "ok so the meeting is at 10:30, no wait, 11:15 on friday", "The meeting is at 11:15 on Friday."),
        (.balanced, "ok so the meeting is at 10:30, no wait, 11:15 on friday", "OK, so the meeting is at 11:15 on Friday."),
        (.polish, "um meet me at 1030 no actually just whenever you can", "Meet me whenever you can."),
        (.polish, "mail it to ram@example.org no sorry sita@example.org", "Please mail it to sita@example.org."),
    ]

    /// Said, and then taken back: such a number doesn't have to be in the answer. Once it is written, it does.
    @Test(arguments: takenBack)
    func whatWasTakenBackCanGo(rewrite: Rewrite, said: String, answer: String) {
        #expect(rewrite.verdict(original: said, answer: answer, isSpoken: true) == .good)
        #expect(rewrite.verdict(original: said, answer: answer) == .refused)
    }

    private static let translated = [
        (Rewrite.balanced, "मलाई भोलि phone गर है", "Call me tomorrow, okay?", WritingLanguage.english),
        (.balanced, "k cha", "How are you?", .english), // longer than what was said, and still the first version
        (.polish, "明天的会议取消了，我来不了", "Tomorrow's meeting has been cancelled. I won't be able to make it.", .english),
        (.polish, "um send it tomorrow", "Send it tomorrow.", .english),
        (.balanced, "um so call me when you reach home okay", "ಮನೆ ತಲುಪಿದ ಮೇಲೆ call ಮಾಡು.", .kannada),
        (.balanced, "um so call me when you reach home okay", "ਘਰ ਪਹੁੰਚ ਕੇ call ਕਰੀਂ।", .punjabi),
        (.polish, "I'm really sorry but I don't think that I can come to the office today because I have a fever", "熱があるので、今日は休みます。", .japanese),
        (.polish, "明日の会議は中止になりました", "Kal ki meeting cancel ho gayi hai, toh aane ki zaroorat nahi.", .hinglish),
    ]

    /// What was said in another language can become longer, or much shorter.
    @Test(arguments: translated)
    func aTranslationIsTaken(rewrite: Rewrite, said: String, answer: String, language: WritingLanguage) {
        #expect(rewrite.verdict(original: said, answer: answer, isSpoken: true, script: .always(language)) == .good)
    }

    @Test(arguments: Rewrite.allCases, WritingLanguage.allCases)
    func alwaysInOneLanguageSaysSoAndNothingElse(rewrite: Rewrite, language: WritingLanguage) {
        let p = rewrite.prompt(isSpoken: true, script: .always(language))
        #expect(p.contains("Output language: \(language.title.uppercased()),") && !p.contains("Never translate") && !p.contains("{"))
    }

    @Test func anAnswerIsNotATranslation() {
        #expect(Rewrite.polish.verdict(original: Self.long, answer: "Sure!", isSpoken: true, script: .always(.english)) == .refused)
        #expect(Rewrite.balanced.verdict(original: "k cha", answer: String(repeating: "I am doing very well. ", count: 5), isSpoken: true, script: .always(.english)) == .refused)
        // Once it is written, it has to stay the same message
        #expect(Rewrite.balanced.verdict(original: Self.long, answer: "Could we move the meeting to Friday?", script: .always(.english)) == .refused)
    }

    @Test func anAnswerToWhatWasSaidIsStillRefused() {
        #expect(Rewrite.polish.verdict(original: "whats the capital of france", answer: "The capital of France is Paris, a city that is widely known for the Eiffel Tower, its museums, and its food.",
                                       isSpoken: true) == .refused)
        #expect(Rewrite.polish.verdict(original: Self.long, answer: "Sure!", isSpoken: true) == .refused)
        #expect(Rewrite.balanced.verdict(original: Self.long, answer: "Sure!", isSpoken: true) == .refused)
    }

    private static let long = "Hey, so I was thinking that maybe we could move the meeting with Ram to Friday at 10:30, if that works for you?"

    @Test(arguments: [
        (Rewrite.balanced, long, "Hey, I was thinking maybe we could move the meeting with Ram to Friday at 10:30, if that works for you?"),
        (.balanced, "cant come tonight sorry", "I can't come tonight, sorry."), // longer is fine too
        (.polish, "cant come tonight", "Unfortunately, I will not be able to come tonight."),
        (.polish, "timi kati baje aauchau", "Timi kati baje aauchhau?"),
        (.polish, long, "Would it be possible to move the meeting with Ram to Friday at 10:30?"),
        (.polish, "how abt wensday", "How about Wednesday?"),
    ])
    func aGoodAnswerIsTaken(rewrite: Rewrite, original: String, answer: String) {
        #expect(rewrite.verdict(original: original, answer: answer) == .good)
    }

    @Test(arguments: [
        (Rewrite.balanced, "Can't come", "Can't come"),
        (.polish, "See you at six.", "See you at six."),
    ])
    func noFurtherIsNoticed(rewrite: Rewrite, original: String, answer: String) {
        #expect(rewrite.verdict(original: original, answer: answer) == .noFurther)
    }

    @Test(arguments: [
        (Rewrite.balanced, long, "Sure!"), // an answer to it
        (.balanced, long, "Could we move the meeting to Friday?"), // lost the time
        (.balanced, "look at https://example.com/menu when you can", "look at the menu"),
        (.balanced, "hello there", ""),
        (.polish, "ask @sam to send 1500", "Please request that @sam send 150."),
        (.polish, "whats the capital of france", "The capital of France is Paris, a city that is widely known for the Eiffel Tower, its museums, and its food."),
        (.polish, "hello", " "),
    ])
    func anAnswerOrALostFactIsRefused(rewrite: Rewrite, original: String, answer: String) {
        #expect(rewrite.verdict(original: original, answer: answer) == .refused)
    }

    // MARK: - Back to the words as they were said

    @Test(arguments: [
        ("Can't come.", "Can't come.", "um cant come", "Can't come.", "", "um cant come"),
        ("Hi Ram. Can't come.", " Can't come.", "um cant come", "Hi Ram. Can't come.", "", "Hi Ram. um cant come"),
        ("Yes. Yes. See you.", " Yes.", "yeah", "Yes. Yes.", " See you.", "Yes. yeah See you."), // the one before the cursor
        // Apps show nothing past a line break
        ("No\n\nNo problem, see you", "No", "um no", "No", "", "um no\n\nNo problem, see you"),
        ("Hi Ram.\nNo\nNo problem", "No", "um no", "No", "\n", "Hi Ram.\num no\nNo problem"),
        ("Yes. Yes. See you.", " Yes.", "yeah", "Yes. Yes.", " See", "Yes. yeah See you."),
        ("No\nNo\nBye", "No", "um no", "No", "", "No\nNo\nBye"), // either could be it
    ])
    func theDictationInTheMessageGoesBack(message: String, inserted: String, raw: String, before: String, after: String, expected: String) {
        #expect(TypingRules.message(message, changing: inserted, to: raw, before: before, after: after) == expected)
    }

    @Test func aMessageWithoutTheDictationStays() {
        #expect(TypingRules.message("Something else", changing: "Can't come.", to: "um cant come", before: "Can't come.", after: "") == "Something else")
        #expect(TypingRules.message("Something", changing: "", to: "um", before: "", after: "") == "Something")
    }
}
