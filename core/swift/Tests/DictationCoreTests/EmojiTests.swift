import Foundation
import Testing
@testable import DictationCore

struct EmojiTests {
    @Test func everyEntryIsOneEmoji() {
        for category in EmojiCategory.allCases {
            let emoji = category.emoji
            #expect(emoji.count > 100, "\(category)")
            #expect(Set(emoji).count == emoji.count, "\(category) repeats an emoji")
            for e in emoji { #expect(e.count == 1, "\(e) is \(e.count) characters") }
        }
        #expect(EmojiCategory.people.emoji.first == "😀")
        #expect(EmojiCategory.flags.emoji.contains("🇳🇵"))
    }

    @Test func leavesOutEmojiThisSystemDoesNotKnow() {
        #expect(EmojiCategory.isKnown("👩‍🔧"))
        #expect(!EmojiCategory.isKnown("\u{1FAFF}")) // unassigned
    }

    @Test func appliesTones() {
        #expect(EmojiTone.medium.apply(to: "👍") == "👍🏽")
        #expect(EmojiTone.dark.apply(to: "👩‍🔧") == "👩🏿‍🔧")
        #expect(EmojiTone.light.apply(to: "☝️") == "☝🏻") // the tone replaces the emoji-style selector
        #expect(EmojiTone.medium.apply(to: "🏋️‍♀️") == "🏋🏽‍♀️")
        #expect(EmojiTone.medium.apply(to: "🤝") == "🤝🏽")
        #expect(EmojiTone.medium.apply(to: "🧑‍🤝‍🧑") == "🧑🏽‍🤝‍🧑🏽")
    }

    @Test func emojiWithoutTonesStayTheSame() {
        for e in ["😀", "❤️", "🏂", "🧑‍🧑‍🧒"] {
            #expect(!EmojiTone.isSupported(by: e))
            #expect(EmojiTone.dark.apply(to: e) == e)
        }
    }

    @Test func everyTonedEmojiIsStillOneCharacter() {
        for e in EmojiCategory.allCases.flatMap(\.emoji) where EmojiTone.isSupported(by: e) {
            #expect(EmojiTone.medium.apply(to: e).count == 1, "\(e)")
        }
    }

    @Test func recentsAreLatestFirstWithoutRepeatsAndCapped() {
        var history = EmojiHistory()
        for e in ["😀", "🎉", "😀"] { history.used(e) }
        #expect(history.recents == ["😀", "🎉"])
        for e in EmojiCategory.food.emoji { history.used(e) }
        #expect(history.recents.count == EmojiHistory.maxRecents)
        #expect(history.recents.first == EmojiCategory.food.emoji.last)
    }

    @Test func remembersTonesAndPersists() throws {
        let name = "EmojiTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var history = EmojiHistory()
        history.setTone(.medium, for: "👍")
        history.used(history.preferred("👍"))
        history.save(to: defaults)
        var loaded = EmojiHistory.load(from: defaults)
        #expect(loaded == history)
        #expect(loaded.recents == ["👍🏽"])
        loaded.setTone(nil, for: "👍")
        #expect(loaded.preferred("👍") == "👍")
    }
}
