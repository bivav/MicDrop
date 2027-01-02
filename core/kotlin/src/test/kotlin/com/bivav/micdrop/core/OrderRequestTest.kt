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
        val result = client.carryOut("Mic drop, make this formal", "call me tmrw", WritingLanguage.ENGLISH, listOf("Lumbini"))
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
        assertEquals(listOf("replace", "undo", "redo", "not_saved", "no_text", "cannot", "dictation"), schema.at("properties", "place").getValue("enum").jsonArray.map { it.jsonPrimitive.content })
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

    /** Which text is meant is for OpenAI to say, when the words aren't plainly its name. It gets the names, never the texts. */
    @Test fun onlyTheNamesOfSavedTextsAreSent() = runBlocking {
        answer("""{"place":"saved: Home address","text":""}""")
        val texts = ClipList().saving("12 Example Street, Kathmandu", "Home address", now = 1).saving("sam@example.com", "", now = 2).favourites.map(::SavedText)
        val result = client.carryOut("Mic drop, put in where I live", "", saved = SavedText.labels(texts))
        assertEquals(SpokenOrder.Result(SpokenOrder.Place.SAVED, "Home address"), result)
        val prompt = sent().getValue("messages").jsonArray.first().jsonObject.getValue("content").jsonPrimitive.content
        assertTrue(prompt.endsWith("\nEmail\nHome address"))
        assertTrue(""""dictation","saved: Email","saved: Home address"]""" in openAI.seen.single().body) // it can't choose another
        assertFalse("Example Street" in openAI.seen.single().body || "sam@" in openAI.seen.single().body)
    }

    /** Other requests stay as they were. */
    @Test fun onlyOrdersAskForAForm() = runBlocking {
        client.proofread("hi")
        assertFalse("response_format" in openAI.seen.single().body)
    }
}
