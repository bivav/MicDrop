import Foundation
import Testing
@testable import DictationCore

@Suite struct TypedRunTests {
    @Test func mirrorsInsertsAndDeletes() {
        var run = TypedRun()
        run.insert("helo")
        run.insert(" ")
        run.insert("thre")
        run.deleteBackward()
        #expect(run.text == "helo thr")
        run.deleteBackward(20)
        #expect(run.text == "")
    }

    @Test func offeredOnlyWithEnoughLetters() {
        #expect(!TypedRun("hi there").isOfferable)        // 7 non-space characters
        #expect(TypedRun("hi theree").isOfferable)
        #expect(!TypedRun("   12345678   ").isOfferable)  // no letters
        #expect(!TypedRun("").isOfferable)
    }

    @Test func replacementKeepsSurroundingWhitespace() {
        let run = TypedRun(" i dont no \n")
        #expect(run.core == "i dont no")
        #expect(run.replacement(fixed: "I don't know") == " I don't know \n")
        #expect(run.replacement(fixed: "  I don't know.\n") == " I don't know. \n")
    }

    @Test func longRunDropsFrontAtWordBoundary() {
        var run = TypedRun()
        for _ in 0..<300 { run.insert("abcd ") }  // 1500 characters
        #expect(run.text.count <= TypedRun.maxLength)
        #expect(run.text.hasPrefix(" abcd"))
    }

    @Test func runIsReplaceableByRestyleRules() {
        // The keyboard replaces the run with the same delete-count logic as re-style.
        let run = TypedRun(" helo there")
        #expect(TypingRules.restyleReplacement(before: "Earlier text helo there", inserted: run.text, selected: nil)
                == run.text.count)
        #expect(TypingRules.restyleReplacement(before: "Earlier text helo ther", inserted: run.text, selected: nil)
                == nil)
    }
}

@Suite struct ProofreadPromptTests {
    @Test func promptKeepsToneAndRomanizedWords() {
        let p = ProofreadPrompt.system
        #expect(p.contains("Never rephrase"))
        #expect(p.contains("gonna"))
        #expect(p.contains("Romanized Nepali or Hindi"))
        #expect(p.contains("keep it lowercase"))
        #expect(p.contains("never answer it"))
        #expect(ProofreadPrompt.userMessage(for: "hi") == "<text>\nhi\n</text>")
    }

    @Test func plausibilityRejectsRewritesAndReplies() {
        #expect(ProofreadPrompt.isPlausible(original: "i dont no wat u mean", fixed: "I don't know what u mean"))
        #expect(ProofreadPrompt.isPlausible(original: "ok", fixed: "Ok."))
        #expect(!ProofreadPrompt.isPlausible(original: "whats the capital of france",
                                             fixed: "The capital of France is Paris, a city known for the Eiffel Tower and great food."))
        #expect(!ProofreadPrompt.isPlausible(original: "can u send me the files from yesterday pls", fixed: "Sure"))
        #expect(!ProofreadPrompt.isPlausible(original: "hello", fixed: ""))
    }
}
