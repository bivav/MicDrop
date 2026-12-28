import Foundation
import Testing
@testable import DictationCore

/// What the app notices while a copy is read, and whether that was iOS asking.
struct PasteQuestionTests {
    private let question = PasteQuestion()

    @Test func nothingHappened() { #expect(!question.wasAsked(waiting: 0)) }

    @Test func anAnswerBringsTheAppBack() {
        question.becameInactive(after: .milliseconds(100))
        question.becameActive()
        #expect(question.wasAsked(waiting: 0))
        question.wentAway() // later
        #expect(question.wasAsked(waiting: 0))
    }

    /// Going to another app makes it inactive as well.
    @Test func leavingTheAppIsNoQuestion() async {
        question.becameInactive(after: .milliseconds(100))
        let question = question
        Task.detached {
            try? await Task.sleep(for: .milliseconds(50))
            question.wentAway()
        }
        #expect(await Task.detached { !question.wasAsked(waiting: 5) }.value)
    }

    /// When iOS doesn't tell how it ended, asking twice is worse.
    @Test func whatHasNoEndIsAQuestion() {
        question.becameInactive(after: .milliseconds(100))
        #expect(question.wasAsked(waiting: 0.01))
    }

    /// A copy still on its way from a Mac, and then a call.
    @Test func whatComesLaterIsSomethingElse() {
        question.becameInactive(after: .seconds(2))
        question.becameActive()
        #expect(!question.wasAsked(waiting: 0))
    }
}
