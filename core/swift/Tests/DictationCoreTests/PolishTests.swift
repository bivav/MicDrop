import Foundation
import Testing
@testable import DictationCore

@Suite struct PolishPromptTests {
    @Test func promptRewritesButKeepsWhatWasSaid() {
        let p = Rewrite.polish.prompt()
        #expect(p.contains("rewrite"))
        #expect(p.contains("Keep every fact, name, number, time, link, and request"))
        #expect(p.contains("Romanized Nepali or Hindi"))
        #expect(p.contains("never answer it"))
        #expect(PolishPrompt.userMessage(for: "hi") == "<text>\nhi\n</text>")
    }

    @Test(arguments: [
        ("yes pls, how abt wensday at 6, im at work til 5", "Yes please! How about Wednesday at 6? I'm at work until 5."),
        ("can u send me the files from yesterday pls", "Could you send me yesterday's files, please?"),
        ("ok", "Okay."),
        ("c u 2nite", "See you tonight!"),
        ("so um the thing is i think that maybe we should probably move the meeting to like friday if thats ok with u",
         "Could we move the meeting to Friday?"),
        ("the total is 10000 for order 48213", "The total for order 48213 is 10,000."),
        ("मलाई ५०० रुपैयाँ पठाइदेऊ न", "कृपया मलाई 500 रुपैयाँ पठाइदेऊ।"),
        ("ok.so can we meet at 5", "OK, so can we meet at 5?"), // a forgotten space is no link
    ])
    func aRewriteIsFine(original: String, polished: String) {
        #expect(PolishPrompt.isPlausible(original: original, polished: polished))
    }

    @Test(arguments: [
        ("whats the capital of france", "The capital of France is Paris, a city known for the Eiffel Tower and great food."),
        ("can u send me the files from yesterday pls", "Sure"),
        ("hello", ""),
        ("send 1500 to ram", "Please send 150 to Ram."),
        ("my number is 9841234567", "My number is 9841234576."),
        ("look at https://example.com/menu pls", "Please look at the menu."),
        ("ask @sam abt it", "Please ask them about it."),
        ("look at example.com/menu when you can please", "Please look at the menu when you can."),
        ("mail me at ram@example.org when its done", "Please email me when it's done."),
        ("its on (example.com) if you need it", "It's on the website if you need it."),
        ("मलाई ५०० रुपैयाँ पठाइदेऊ न", "कृपया मलाई रुपैयाँ पठाइदेऊ।"),
    ])
    func anAnswerOrALostFactIsRefused(original: String, polished: String) {
        #expect(!PolishPrompt.isPlausible(original: original, polished: polished))
    }
}
