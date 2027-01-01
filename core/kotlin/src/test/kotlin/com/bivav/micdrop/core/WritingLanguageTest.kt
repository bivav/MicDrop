package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/** What is told to OpenAI when everything is written in one language. */
class WritingLanguageTest {
    private fun isOnlyIn(prompt: String, language: WritingLanguage) {
        assertTrue("Output language: ${language.title.uppercase()}," in prompt && "natural, everyday ${language.title}." in prompt, prompt)
        assertEquals(1, prompt.split("Output language:").size - 1)
        for (other in listOf("Never translate", "{")) assertFalse(other in prompt, "$other in $prompt")
    }

    @Test fun theseCanBeChosen() = assertEquals(
        listOf("English", "Hinglish", "Hindi", "Nepali", "Romanized Nepali", "Punjabi", "Kannada", "Japanese"), WritingLanguage.entries.map { it.title },
    )

    /** English, Nepali, or both in one sentence: each word as it was said. */
    @Test fun whatIsSpokenStaysInItsLanguage() {
        for (style in listOf(WritingStyle.BALANCED, WritingStyle.POLISH)) {
            val rules = AppSettings(style).prompt(null)
            for (rule in listOf("Every word stays in the language it was said in", "Nepali is never turned into Hindi", "\"bistarai-bistarai\"", "never \"chha\"", "\"Annie\"", "\"La la\"", "means yes", "Swear words", "ta, tero, chas", "timi, timro, chau", "tapai, hajur")) {
                assertTrue(rule in rules, rule)
            }
        }
        assertFalse("(um, uh, like," in AppSettings(WritingStyle.BALANCED).prompt(null))
        // The choices to always write in have rules of their own
        assertFalse(CleanupPrompt.scriptRules(OutputScript.Romanized) in AppSettings(writesIn = WritingLanguage.ROMANIZED_NEPALI).prompt(null))
    }

    /** The same rule as while dictating. What was typed by hand gets none, and Polish and Raw add none to anything. */
    @Test fun onlyBalancedAddsAnEmojiAndOnlyToWhatWasSaid() {
        val rule = "end it with 1 fitting emoji"
        val none = "Do not add emojis"
        for (script in listOf(null, OutputScript.Romanized, OutputScript.Nepali, OutputScript.Always(WritingLanguage.ENGLISH))) {
            val spoken = Rewrite.BALANCED.prompt(isSpoken = true, script = script)
            assertTrue(rule in spoken && none !in spoken, spoken)
            assertTrue(rule in AppSettings(WritingStyle.BALANCED).prompt(script))
            for (prompt in listOf(Rewrite.BALANCED.prompt(script = script), Rewrite.POLISH.prompt(isSpoken = true, script = script), Rewrite.POLISH.prompt(script = script))) {
                assertTrue(none in prompt && rule !in prompt && "{" !in prompt, prompt)
            }
            assertFalse(rule in AppSettings(WritingStyle.POLISH).prompt(script))
        }
        assertFalse(rule in CleanupPrompt.raw(OutputScript.Always(WritingLanguage.ENGLISH)))
        assertTrue(Prompts.emojis in Prompts.levelBalanced) // one rule, so that the two don't drift apart
    }

    /** Not both: "never translate" beside "translate" would leave it to chance. */
    @Test fun itTakesThePlaceOfTheSpeakersOwnLanguage() {
        for (language in WritingLanguage.entries) {
            for (settings in listOf(AppSettings(WritingStyle.POLISH), AppSettings(WritingStyle.BALANCED), AppSettings(WritingStyle.POLISH, "MINE"))) {
                val prompt = settings.copy(writesIn = language).prompt(null)
                isOnlyIn(prompt, language)
                assertFalse("romanized" in prompt || "exactly as spoken" in prompt)
                assertTrue("never answer it" in prompt && prompt.endsWith("The transcript is between <transcript> tags.\n"))
            }
        }
    }

    /** "Always" is also when Raw is chosen or the mic is held: the words as they were said, in that language. */
    @Test fun rawIsInItToo() {
        for (language in WritingLanguage.entries) for (style in WritingStyle.entries) {
            val prompt = AppSettings(style, "MINE", writesIn = language).prompt(null, isRaw = true)
            isOnlyIn(prompt, language)
            assertTrue("Editing level: RAW" in prompt && "MINE" !in prompt && "BALANCED" !in prompt)
        }
        // Nothing is typed while it is said: it would be in the wrong language
        assertFalse(AppSettings(typesRawLive = true, writesIn = WritingLanguage.HINDI).typesLive(isRaw = true))
        assertTrue(AppSettings(typesRawLive = true).typesLive(isRaw = true))
        assertFalse(AppSettings(typesRawLive = true).typesLive(isRaw = false))
    }

    @Test fun withoutOneNothingIsTranslated() {
        for (style in WritingStyle.entries) {
            val prompt = AppSettings(style).prompt(null)
            assertTrue("Never translate" in prompt && "exactly as spoken" in prompt && "Output language" !in prompt && "{" !in prompt)
        }
    }

    /** The examples are what the model copies: one in the wrong letters would teach it those. */
    @Test fun theExamplesAreInItsOwnLetters() {
        val latin = 0x20..0x7E
        val own = mapOf(
            WritingLanguage.ENGLISH to latin, WritingLanguage.HINGLISH to latin, WritingLanguage.ROMANIZED_NEPALI to latin,
            WritingLanguage.HINDI to 0x0900..0x097F, WritingLanguage.NEPALI to 0x0900..0x097F, WritingLanguage.PUNJABI to 0x0A00..0x0A7F,
            WritingLanguage.KANNADA to 0x0C80..0x0CFF, WritingLanguage.JAPANESE to 0x3000..0x9FFF,
        )
        for (language in WritingLanguage.entries) {
            val written = CleanupPrompt.scriptRules(OutputScript.Always(language)).split("→ \"").drop(1).map { it.substringBefore('"') }
            assertTrue(written.size >= 3)
            for (text in written) {
                val letters = text.filter { it.code > 0x7E && it.code !in 0x2010..0x2026 && it != '।' }
                assertTrue(letters.all { it.code in own.getValue(language) }, text)
                assertEquals(own[language] == latin, letters.isEmpty(), text)
            }
        }
    }

    /** As people in Nepal text it. Hindi is close, and the model knows more of it. */
    @Test fun romanizedNepaliIsNepaliAsPeopleTextIt() {
        val rules = CleanupPrompt.scriptRules(OutputScript.Always(WritingLanguage.ROMANIZED_NEPALI))
        for (rule in listOf("never in Devanagari", "Nepali, not Hindi", "ta, timi, tapai", "\"cha\"")) assertTrue(rule in rules, rule)
        assertNotEquals(AppSettings(writesIn = WritingLanguage.NEPALI).prompt(null), AppSettings(writesIn = WritingLanguage.ROMANIZED_NEPALI).prompt(null))
    }

    /** "… in English" is English when another language is always written, and only the letters when none is. */
    @Test fun whatWasAskedForComesBeforeTheChoice() {
        for (language in WritingLanguage.entries) {
            val on = AppSettings(writesIn = language)
            assertEquals(OutputScript.Always(language), on.script(null))
            assertEquals(OutputScript.Always(WritingLanguage.ENGLISH), on.script(OutputScript.Romanized))
            for (asked in listOf(OutputScript.Nepali, OutputScript.Hindi)) assertEquals(asked, on.script(asked))
        }
        for (asked in listOf(null, OutputScript.Romanized, OutputScript.Hindi)) assertEquals(asked, AppSettings().script(asked))
    }

    /** What was said in another language can become longer, or much shorter. */
    @Test fun aTranslationIsTaken() {
        val good = listOf(
            Triple("मलाई भोलि phone गर है", "Call me tomorrow, okay?", WritingLanguage.ENGLISH),
            Triple("k cha", "How are you?", WritingLanguage.ENGLISH),
            Triple("明天的会议取消了，我来不了", "Tomorrow's meeting has been cancelled. I won't be able to make it.", WritingLanguage.ENGLISH),
            Triple("um so call me when you reach home okay", "ਘਰ ਪਹੁੰਚ ਕੇ call ਕਰੀਂ।", WritingLanguage.PUNJABI),
            Triple("I'm really sorry but I don't think that I can come to the office today because I have a fever", "熱があるので、今日は休みます。", WritingLanguage.JAPANESE),
        )
        for ((said, answer, language) in good) for (rewrite in Rewrite.entries) {
            assertEquals(Rewrite.Verdict.GOOD, rewrite.verdict(said, answer, isSpoken = true, script = OutputScript.Always(language)), answer)
        }
        val english = OutputScript.Always(WritingLanguage.ENGLISH)
        val long = "Hey, so I was thinking that maybe we could move the meeting with Ram to Friday at 10:30, if that works for you?"
        assertEquals(Rewrite.Verdict.REFUSED, Rewrite.POLISH.verdict(long, "Sure!", isSpoken = true, script = english))
        assertEquals(Rewrite.Verdict.REFUSED, Rewrite.BALANCED.verdict("k cha", "I am doing very well. ".repeat(5), isSpoken = true, script = english))
        // Once it is written, it has to stay the same message
        assertEquals(Rewrite.Verdict.REFUSED, Rewrite.BALANCED.verdict(long, "Could we move the meeting to Friday?", script = english))
    }

    @Test fun theRowSaysSoAndNothingElse() {
        for (language in WritingLanguage.entries) for (rewrite in Rewrite.entries) isOnlyIn(rewrite.prompt(isSpoken = true, script = OutputScript.Always(language)), language)
    }
}
