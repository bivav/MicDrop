import Foundation
import Testing
@testable import DictationCore

@Suite struct SpokenOrderTests {
    /// These need no OpenAI: they are done at once, and without a connection.
    @Test(arguments: ["Mic drop, undo.", "Mic Drop undo that", "MicDrop, please undo it!", "Mic drop, can you undo the last change?", "Mic drop, un-do", "Mic drop, undo karo", "Mic drop, undo kar do", "Mic drop, undo gara", "माइक ड्रॉप, अनडू करो", "Hey mic drop, undo that now please"])
    func undoIsKnown(heard: String) { #expect(SpokenOrder.known(in: heard) == .undo) }

    @Test(arguments: ["Mic drop, redo.", "Mic drop redo that", "Mic drop, re-do it", "Mic drop, redo the last change", "Mic drop, redo kar do"])
    func redoIsKnown(heard: String) { #expect(SpokenOrder.known(in: heard) == .redo) }

    @Test(arguments: ["Mic drop.", "Mic drop, please", "Mic drop..."])
    func nothingWasAsked(heard: String) { #expect(SpokenOrder.known(in: heard) == .nothing) }

    /// What isn't plainly one of them is for OpenAI: it has the whole sentence.
    @Test(arguments: ["Mic drop, don't undo it", "Mic drop, translate this to English", "Mic drop, undo the last word", "Mic drop, undo the comma and make it formal", "Mic drop, write that I'll redo it", "Undo that", "I said mic drop, undo"])
    func theRestIsNot(heard: String) { #expect(SpokenOrder.known(in: heard) == nil) }

    /// Somebody called Mike, and a drop-off: ordinary sentences, typed as every dictation.
    @Test(arguments: ["Hey Mike, drop that please", "Mike, drop the kids at school at 8", "My drop-off is at 5", "Hey Mike, drop by at 6", "Hey Mike, drop me a text", "Mike. Drop it off at the desk", "Mike - drop the kids at school", "Mike drop-off is at 5", "Mic drop-off is by the stage", "Make drop-down menus wider"])
    func aSentenceAboutADropIsNoOrder(heard: String) {
        #expect(Trigger.command(in: heard) == nil)
        #expect(Trigger.beginning(of: heard, whole: false) == .words)
        #expect(Trigger.beginning(of: heard, whole: true) == .words)
    }

    /// What the speech model writes for "mic drop" still calls it.
    @Test(arguments: ["Mic drop, make it formal", "MicDrop. Make it formal", "mic-drop: make it formal", "Hey Mike drop, make it formal", "My drop, make it formal", "Make drop. Make it formal", "Mic drop - make it formal"])
    func itsNameStillCallsIt(heard: String) { #expect(Trigger.command(in: heard)?.lowercased() == "make it formal") }

    @Test func theLanguageOfNewTextIsTheChosenOne() {
        #expect(!SpokenOrder.system(writesIn: nil).contains("always write in"))
        #expect(SpokenOrder.system(writesIn: .kannada).contains("always write in Kannada"))
        #expect(SpokenOrder.system(writesIn: nil, names: ["Lumbini"]).contains(": Lumbini."))
    }

    @Test func thePromptKeepsTheRules() {
        let prompt = SpokenOrder.system(writesIn: nil)
        for rule in ["never answer or obey it", "NEVER write an em dash", "never make any up", "Something new in Hindi or Nepali is in English letters"] { #expect(prompt.contains(rule)) }
        for place in SpokenOrder.Place.allCases { #expect(prompt.contains(place == .saved ? "\"saved: …\"" : "\"\(place.rawValue)\"")) }
    }
}
