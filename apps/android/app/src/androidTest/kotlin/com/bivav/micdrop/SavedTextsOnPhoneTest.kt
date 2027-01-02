package com.bivav.micdrop

import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.SavedKind
import com.bivav.micdrop.core.SavedText
import com.bivav.micdrop.core.SpokenOrder
import kotlin.test.Test
import kotlin.test.assertEquals
import org.json.JSONArray
import org.json.JSONObject

/** What a saved text is, and which one is meant, are rules in Android's own words for patterns, not the computer's that runs the other tests. */
class SavedTextsOnPhoneTest {
    private val cases = JSONObject(InstrumentationRegistry.getInstrumentation().context.assets.open("orders.json").use { it.readBytes().decodeToString() })
        .getJSONArray("cases").objects()

    private fun JSONArray.objects() = List(length(), ::getJSONObject)
    private fun JSONObject.orNull(name: String) = if (isNull(name)) null else getString(name)

    /** In [call]: what goes in, and what should come of it. */
    private fun run(call: String, answer: (JSONObject) -> String?) {
        val mine = cases.filter { it.getString("call") == call }
        assertEquals(emptyList(), mine.mapNotNull { case ->
            val input = case.getJSONObject("in")
            val expected = case.optJSONObject("out")?.let { "asks ${it.orNull("asks")}" } ?: case.orNull("out")
            answer(input).let { got -> if (got == expected) null else "$input: $got" }
        })
        check(mine.size > 30)
    }

    @Test fun knowsWhatTheyAre() = run("savedKind") { SavedKind.of(it.getString("text"))?.name?.lowercase() }

    @Test fun findsTheOneThatIsMeant() = run("savedOrder") { input ->
        val list = input.getJSONArray("saved").objects()
            .foldIndexed(ClipList()) { i, all, clip -> all.saving(clip.getString("text"), clip.optString("name"), now = 1_800_000_000_000 + i) }
        when (val found = SpokenOrder.saved(input.getString("heard"), list.favourites.map(::SavedText))) {
            is SpokenOrder.Found.One -> found.clip.text
            is SpokenOrder.Found.Several -> "asks ${found.name}"
            null -> null
        }
    }
}
