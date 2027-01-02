package com.bivav.micdrop.wear

import com.bivav.micdrop.core.WatchAsk
import com.bivav.micdrop.core.WatchReply
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.wear.generated.WearText
import kotlin.test.Test
import kotlin.test.assertEquals

class PhoneWriterTest {
    @Test
    fun `the phone's text is typed`() {
        assertEquals(Written.Text("Hi"), written(WatchReply.Text("Hi")))
    }

    @Test
    fun `without a key on the phone, it says where to add one`() {
        assertEquals(Written.Failed(WearText.Keyboard.noKey), written(WatchReply.NoKey))
    }

    @Test
    fun `what went wrong on the phone is shown`() {
        assertEquals(Written.Failed("No"), written(WatchReply.Failed("No")))
    }

    @Test
    fun `the ask has the watch's Raw, language and length`() {
        val ask = ask(Recording(byteArrayOf(1), seconds = 2.5), Request(isRaw = true, language = WritingLanguage.HINDI))
        assertEquals(WatchAsk(isRaw = true, language = WritingLanguage.HINDI, seconds = 2.5, mimeType = "audio/mp4"), ask)
    }
}
