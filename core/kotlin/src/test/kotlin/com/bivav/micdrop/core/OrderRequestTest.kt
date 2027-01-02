package com.bivav.micdrop.core

import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import mockwebserver3.MockResponse

/** What OpenAI is asked for "Mic drop, …". What its answers mean is in `shared/examples/orders.json`. */
class OrderRequestTest {
    private val openAI = FakeOpenAI()
    private val client = openAI.client()

    @AfterTest fun stop() = openAI.close()

    private fun answer(content: String, reason: String = "stop") {
        openAI.chat = MockResponse(body = buildJsonObject {
            putJsonArray("choices") {
                addJsonObject {
                    putJsonObject("message") { put("content", content) }
                    put("finish_reason", reason)
                }
            }
        }.toString())
    }

    private fun sent(): JsonObject = Json.parseToJsonElement(openAI.seen.single().body).jsonObject
    private fun JsonObject.at(vararg path: String) = path.fold(this) { inside, name -> inside.getValue(name).jsonObject }

    @Test fun theWholeSentenceAndTheTextAreSent() = runBlocking {
        answer("""{"place":"replace","text":" Could you call me tomorrow? "}""")
        val result = client.carryOut("Mic drop, make this formal", "call me tmrw", writesIn = WritingLanguage.ENGLISH, names = listOf("Lumbini"))
        assertEquals(SpokenOrder.Result(SpokenOrder.Place.REPLACE, "Could you call me tomorrow?"), result)
        assertEquals(FakeOpenAI.CHAT, openAI.seen.single().path)
        val messages = sent().getValue("messages").jsonArray.map { it.jsonObject.getValue("content").jsonPrimitive.content }
        assertEquals("<order>\nMic drop, make this formal\n</order>\n<text>\ncall me tmrw\n</text>", messages[1])
        assertEquals(SpokenOrder.system(WritingLanguage.ENGLISH, listOf("Lumbini")), messages[0])
        assertEquals(JsonPrimitive(false), sent()["store"])
        // OpenAI can only answer with one of the places
        val form = sent().at("response_format", "json_schema")
        val schema = form.at("schema")
        assertEquals("json_schema", sent().at("response_format").getValue("type").jsonPrimitive.content)
        assertTrue(form.getValue("strict").jsonPrimitive.boolean)
        assertFalse(schema.getValue("additionalProperties").jsonPrimitive.boolean)
        assertEquals(listOf("place", "text"), schema.getValue("required").jsonArray.map { it.jsonPrimitive.content })
        assertEquals((SpokenOrder.Place.entries - SpokenOrder.Place.NO_TEXT).map { it.word }, schema.at("properties", "place").getValue("enum").jsonArray.map { it.jsonPrimitive.content })
        assertFalse("enum" in schema.at("properties", "text"))
    }

    /** "Write that I'm busy" is short, and what comes of it needn't be. */
    @Test fun somethingNewHasRoom() = runBlocking {
        answer("""{"place":"no_text","text":""}""")
        assertEquals(SpokenOrder.Place.NO_TEXT, client.carryOut("Mic drop, translate this", "").place)
        assertContains(openAI.seen.single().body, "<no_text>The box is empty.<")
        assertEquals("3000", sent().getValue("max_completion_tokens").jsonPrimitive.content)
    }

    /** A whole text is never replaced with part of one, or with something that isn't one. */
    @Test fun anAnswerThatIsNoneIsRefused() = runBlocking {
        for ((content, reason) in listOf(
            """{"place":"replace","text":"Could y""" to "length", """{"place":"replace","text":"Could you"}""" to "length", "Sure! Here it is" to "stop",
            """{"place":"somewhere","text":"x"}""" to "stop", """{"place":"replace","text":"  "}""" to "stop",
        )) {
            answer(content, reason)
            assertFailsWith<DictationError.EmptyResponse> { client.carryOut("Mic drop, make this formal", "call me") }
        }
    }

    /** They are in the text already. A text of which only the end was read says so, or "make this shorter" would seem to be about all of it. */
    @Test fun whatWasSaidBeforeAndAPartAreSentAsSuch() = runBlocking {
        answer("""{"place":"add","text":"Happy birthday!"}""")
        val result = client.carryOut("Mic drop, add a wish", "Hi Ram. See you", saidBefore = "See you", isWhole = false)
        assertEquals(SpokenOrder.Result(SpokenOrder.Place.ADD, "Happy birthday!"), result)
        assertEquals(
            "<order>\nMic drop, add a wish\n</order>\n<said_before>\nSee you\n</said_before>\n<text part=\"the end of a longer text\">\nHi Ram. See you\n</text>",
            sent().getValue("messages").jsonArray[1].jsonObject.getValue("content").jsonPrimitive.content,
        )
    }

    /** The box is only emptied when that is said in so many words: an answer that got lost isn't one. */
    @Test fun onlyClearEmptiesTheBox() = runBlocking {
        answer("""{"place":"clear","text":""}""")
        assertEquals(SpokenOrder.Result(SpokenOrder.Place.CLEAR), client.carryOut("Mic drop, delete everything", "call me"))
        // "Write a better one", and there is nothing yet
        answer("""{"place":"replace","text":""}""")
        assertEquals(SpokenOrder.Place.NO_TEXT, client.carryOut("Mic drop, write a better one", "").place)
    }

    /** The AI now and then writes a part of a Hinglish message in Hindi letters. */
    @Test fun aMessageHasOneKindOfLetters() = runBlocking {
        for ((order, text, stays) in listOf(
            Triple("Mic drop, ek message likho", "Aaj ka din accha hai. खुश रहो!", false),
            Triple("Mic drop, write this in Hindi", "Aaj ka din accha hai. खुश रहो!", true),
            Triple("Mic drop, translate this", "मंगलवार की meeting के लिए files भेज दो", true),
        )) {
            answer("""{"place":"replace","text":"$text"}""")
            val written = client.carryOut(order, "").text
            assertEquals(stays, written == text, order)
            assertEquals(stays, EnglishLetters.missing(written), order)
        }
        assertContains(EnglishLetters.evened("Aaj ka din aapka accha ho! खुश रहो. Bye"), "! Khush")
        assertContains(EnglishLetters.evened("aaj ka din accha hai. खुश रहो"), ". khush")
    }

    /** "We have two ideas: Mic Drop, and Voice": it would take the place of all that is in the box. */
    @Test fun anAnswerThatOnlySaysItBackIsNoOrder() = runBlocking {
        answer("""{"place":"replace","text":"Mic Drop and Voice."}""")
        assertEquals(SpokenOrder.Place.DICTATION, client.carryOut("Mic Drop, and Voice.", "We have two ideas:", saidBefore = "We have two ideas:").place)
    }

    /** Other requests stay as they were. */
    @Test fun onlyOrdersAskForAForm() = runBlocking {
        client.proofread("hi")
        assertFalse("response_format" in openAI.seen.single().body)
    }
}
