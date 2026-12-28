import Foundation
import Testing
@testable import DictationCore

struct SpokenNamesTests {
    @Test func whatIsTypedBecomesNames() {
        #expect(SpokenNames.adding("Lumbini", to: []) == ["Lumbini"])
        #expect(SpokenNames.adding("  Patan , Mochi\nBhaktapur\n\n", to: ["Lumbini"]) == ["Patan", "Mochi", "Bhaktapur", "Lumbini"])
        #expect(SpokenNames.adding(" , \n", to: ["Lumbini"]) == ["Lumbini"])
        // Typed again, the new spelling counts, in the same place
        #expect(SpokenNames.adding("LUMBINI", to: ["Mochi", "Lumbini"]) == ["Mochi", "LUMBINI"])
    }

    /// OpenAI refuses the whole request over one of these letters.
    @Test func nothingIsSentThatOpenAIRefuses() {
        #expect(SpokenNames.clean(["<b>Lumbini</b>", "a\r\nb", " ", "lumbini b", "Lumbini", "LUMBINI"]) == ["bLumbini/b", "a b", "lumbini b", "Lumbini"])
        #expect(SpokenNames.clean([String(repeating: "x", count: 200)]).first?.count == SpokenNames.longest)
        let many = (0..<150).map { "Name \($0)" }
        #expect(SpokenNames.clean(many) == Array(many.prefix(SpokenNames.most)))
        // A full list keeps what is in it
        let full = Array(many.prefix(SpokenNames.most))
        #expect(SpokenNames.adding("One more", to: full) == full)
    }

    /// A list that is pasted can be longer than the room there is. Nothing of it goes without a word.
    @Test func whatHasNoRoomIsLeft() {
        let names = (0..<98).map { "Name \($0)" }, typed = "Patan, Mochi\n name 3 ,Bhaktapur, <>,Lumbini"
        let all = SpokenNames.adding(typed, to: names)
        #expect(all.count == SpokenNames.most && all.prefix(2) == ["Patan", "Mochi"])
        #expect(SpokenNames.left(of: typed, in: all) == "Bhaktapur, Lumbini")
        #expect(SpokenNames.left(of: "Lumbini", in: all) == "Lumbini")
        #expect(SpokenNames.left(of: typed, in: SpokenNames.adding(typed, to: [])).isEmpty)
        #expect(SpokenNames.left(of: " , \n", in: []).isEmpty)
        // More than there is room for at all
        let many = (0..<150).map { "Name \($0)" }.joined(separator: ",")
        #expect(SpokenNames.left(of: many, in: SpokenNames.adding(many, to: [])).split(separator: ",").count == 50)
    }

    @Test func aPromptOnlyChangesWithNames() {
        #expect(SpokenNames.told("PROMPT", []) == "PROMPT")
        let told = SpokenNames.told("PROMPT\n", ["Lumbini", "Mochi"])
        #expect(told.hasPrefix("PROMPT\n") && told.contains("Lumbini, Mochi") && !told.contains("{names}"))
    }

    /// In every style, with the user's own prompt, and in another language.
    @Test func everyDictationIsToldTheNames() {
        for style in WritingStyle.allCases {
            for (custom, language) in [("", nil), ("MINE", nil), ("", WritingLanguage.hindi)] {
                let plain = AppSettings(style: style, customCleanupPrompt: custom, writesIn: language)
                var named = plain
                named.names = ["Lumbini"]
                for isRaw in [false, true] {
                    let prompt = named.effectivePrompt(script: nil, isRaw: isRaw)
                    #expect(prompt == SpokenNames.told(plain.effectivePrompt(script: nil, isRaw: isRaw), ["Lumbini"]) && prompt.contains("Lumbini"))
                }
            }
        }
    }

    @Test func theyAreKept() throws {
        let suite = "test-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        #expect(AppSettings.load(from: d).names.isEmpty)
        AppSettings(names: ["Lumbini", "Mochi"]).save(to: d)
        #expect(AppSettings.load(from: d).names == ["Lumbini", "Mochi"])
        // The keyboard changed the style meanwhile
        let merged = AppSettings(style: .raw).taking(from: AppSettings(), to: AppSettings(names: ["Lumbini"]))
        #expect(merged.names == ["Lumbini"] && merged.style == .raw)
    }

    @Test func theLiveLineIsToldThem() throws {
        let session = LiveSession.settings(words: ["Lumbini"])["session"] as? [String: Any]
        let input = (session?["audio"] as? [String: Any])?["input"] as? [String: Any]
        let words = try #require((input?["transcription"] as? [String: Any])?["keywords"] as? [String])
        #expect(words.last == "Lumbini")
    }
}
