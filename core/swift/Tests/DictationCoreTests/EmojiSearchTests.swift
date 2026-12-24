import Foundation
import Testing
@testable import DictationCore

struct EmojiSearchTests {
    /// Shared: building the index is the slow part.
    private static let search = EmojiSearch()

    private func results(_ query: String, recents: [String] = []) -> [String] {
        Self.search.results(for: query, recents: recents)
    }

    @Test(arguments: [
        ("lol", "😂"), ("haha", "😂"), ("laugh", "😂"), ("heart", "❤️"), ("love", "❤️"), ("fire", "🔥"), ("lit", "🔥"),
        ("cat", "🐱"), ("dog", "🐶"), ("nepal", "🇳🇵"), ("india", "🇮🇳"), ("thumbs up", "👍"), ("ty", "🙏"),
        ("thanks", "🙏"), ("please", "🙏"), ("pray", "🙏"), ("namaste", "🙏"), ("congrats", "🎉"), ("party", "🥳"),
        ("birthday", "🎂"), ("cry", "😭"), ("sad", "😢"), ("angry", "😡"), ("ok", "👌"), ("yes", "👍"), ("no", "👎"),
        ("clap", "👏"), ("sleepy", "😴"), ("sick", "🤒"), ("money", "💰"), ("beer", "🍺"), ("coffee", "☕️"),
        ("pizza", "🍕"), ("momo", "🥟"), ("rain", "🌧️"), ("sun", "☀️"), ("tiger", "🐯"), ("usa", "🇺🇸"), ("korea", "🇰🇷"),
        ("scotland", "🏴󠁧󠁢󠁳󠁣󠁴󠁿"), ("shrug", "🤷"), ("robot", "🤖"),
    ])
    func findsTheObviousEmojiFirst(query: String, expected: String) {
        let found = results(query)
        // The versions of one person (🤷‍♀️ 🤷 🤷‍♂️) come together, in the panel's order.
        #expect(found.prefix(expected == "🤷" ? 3 : 1).contains(expected), "\(query): \(found.prefix(8))")
    }

    @Test func aBeginningIsEnough() {
        #expect(results("hear").prefix(8).contains("❤️"))
        #expect(results("nep").first == "🇳🇵")
        #expect(results("birthd").first == "🎂")
    }

    @Test func everyWordMustMatch() {
        #expect(results("red heart").first == "❤️")
        #expect(results("black heart").first == "🖤")
        #expect(results("cat heart").first == "😻")
        #expect(results("woman cook") == ["👩‍🍳"])
        #expect(results("nepal flag").first == "🇳🇵")
        #expect(results("new zealand") == ["🇳🇿"])
        #expect(!results("thumbs up").contains("👎"))
        #expect(results("cat pizza").isEmpty)
    }

    @Test func joinedEmojiAreFoundByWhatTheyShow() {
        for job in ["cook", "chef"] {
            #expect(Set(results(job).prefix(3)) == ["👩‍🍳", "🧑‍🍳", "👨‍🍳"], "\(job)")
        }
        #expect(results("facepalm").contains("🤦‍♀️"))
        #expect(results("curly hair").count == 3)
        #expect(results("man turban") == ["👳", "👳‍♂️"])
    }

    @Test func littleWordsCaseAccentsAndPluralsDoNotMatter() {
        #expect(results("Thank you").first == "🙏")
        #expect(results("I love you").first == "❤️")
        #expect(results("Happy birthday!").first == "🎂")
        #expect(results("statue o") == ["🗽"])
        #expect(results("statue of liberty") == ["🗽"])
        #expect(results("  LOL. ").first == "😂")
        #expect(results("Türkiye") == ["🇹🇷"])
        #expect(results("dragons").prefix(2).contains("🐉"))
        #expect(results("you").first == "🫵")
    }

    @Test func wholeWordsComeBeforeBeginningsAndMainBeforeIncidental() throws {
        let cats = results("cat")
        let face = try #require(cats.firstIndex(of: "🐱")), tears = try #require(cats.firstIndex(of: "😹"))
        #expect(face < tears)
        let ants = results("ant")
        #expect(ants.first == "🐜")
        #expect(ants.contains("🇦🇶")) // Antarctica
    }

    @Test func recentsWinBetweenEqualsOnly() {
        #expect(results("lol", recents: ["🍕", "🤣"]).first == "🤣")
        #expect(results("cat", recents: ["😹"]).first == "🐱")
        #expect(results("yes", recents: ["👌🏽"]).first == "👌") // in any skin tone, given back without one
    }

    @Test func nothingFound() {
        #expect(results("qzx").isEmpty)
        #expect(results("lol qzx").isEmpty)
        #expect(results("नेपाल").isEmpty)
    }

    @Test func anEmptyQueryShowsRecentsOrCommonEmoji() {
        #expect(results("", recents: ["👍🏽", "🎉"]) == ["👍🏽", "🎉"])
        #expect(results(" . ").first == "😂")
        #expect(EmojiSearch.suggestions(recents: ["\u{1FAFF}"]).first == "😂") // unassigned: would be an empty box
        let known = Set(EmojiCategory.allCases.flatMap(\.emoji))
        #expect(EmojiSearch.suggestions(recents: []).allSatisfy(known.contains))
    }

    @Test func unknownRecentsAreIgnored() {
        #expect(results("lol", recents: ["\u{1FAFF}", "x", ""]).first == "😂")
        #expect(!results("lol", recents: ["\u{1FAFF}"]).contains("\u{1FAFF}"))
    }

    @Test func resultsAreLimitedAndUnique() {
        for query in ["a", "face", "flag", "w", "s"] {
            let found = results(query)
            #expect(found.count == EmojiSearch.maxResults, "\(query)")
            #expect(Set(found).count == found.count, "\(query)")
        }
    }

    @Test func keywordRowsAreWellFormed() {
        let known = Set(EmojiCategory.allCases.flatMap(\.emoji))
        var seen: Set<String> = []
        for row in EmojiData.keywords.split(separator: "\n") {
            let parts = row.split(separator: ":")
            #expect(parts.count == 2, "\(row)")
            for term in parts[0].split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                #expect(seen.insert(term).inserted, "\(term) is in two rows")
            }
            let emoji = parts[1].split(separator: " ").map(String.init)
            #expect(Set(emoji).count == emoji.count, "\(row) repeats an emoji")
            for e in emoji { #expect(known.contains(e), "\(e) in \(parts[0]) isn't in the catalogue") }
        }
    }
}
