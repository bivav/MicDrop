package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.SettingsStore
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class OpensOnMicTest {
    /** The keyboard goes away and comes up again. */
    private fun Bench.reopen() {
        controller.closed()
        controller.opened()
        pass(1)
    }

    @Test fun `the keyboard opens on the mic to begin with, every time it comes up`() = bench(opensOnMic = true) {
        assertTrue(AppSettings().opensOnMic)
        assertEquals(Screen.MIC, screen)
        controller.showKeys()
        assertEquals(Screen.KEYS, screen)
        reopen()
        assertEquals(Screen.MIC, screen)
    }

    @Test fun `without keys, it is only its bar, and opens on that`() = bench(opensOnMic = true) {
        assertEquals(Screen.MIC, screen)
        settings { it.copy(withoutKeys = true) }
        reopen()
        assertEquals(Screen.KEYS, screen)
        assertTrue(controller.state.isBare)
        controller.dictation.tapMic()
        pass(1)
        assertEquals(Screen.KEYS, screen) // it listens in the bar, as it always did
    }

    @Test fun `set to the keys, it opens on the keys`() = bench(opensOnMic = true) {
        assertEquals(Screen.MIC, screen)
        settings { it.copy(opensOnMic = false) }
        reopen()
        assertEquals(Screen.KEYS, screen)
        assertFalse(SettingsStore(folder).load().opensOnMic)
    }

    @Test fun `a tap on the big mic listens there, and the keys come once the message is in the box`() = bench("Hey.", opensOnMic = true) { box ->
        assertEquals(Screen.MIC, screen)
        controller.dictation.tapMic()
        assertEquals(Screen.MIC, screen)
        pass(1)
        assertTrue(recorder.isRecording)
        pass(2000)
        assertEquals(Screen.MIC, screen)
        meanwhile = { assertEquals(Screen.MIC, screen) } // while it writes
        controller.dictation.tapMic()
        pass(10)
        assertText("Hey. Hello there.", box)
        assertEquals(Screen.KEYS, screen)
    }

    @Test fun `holding the big mic is Raw`() = bench(opensOnMic = true) {
        controller.dictation.holdMic()
        pass(1)
        assertEquals(Mic.Recording(0, isRaw = true), mic)
        assertEquals(Screen.MIC, screen)
    }

    @Test fun `with nothing typed it is back on the big mic`() = bench(opensOnMic = true) { box ->
        controller.dictation.tapMic()
        pass(2000)
        controller.dictation.cancel()
        pass(10)
        assertEquals(Screen.MIC, screen)
        transcript = ""
        answers("")
        dictate()
        assertEquals(Screen.MIC, screen)
        offline = true
        dictate()
        assertEquals(Screen.MIC, screen)
        assertText("", box)
    }

    @Test fun `passwords, numbers and addresses open on the keys`() = bench(opensOnMic = true) {
        go(PretendBox(), BoxKind(holdsWriting = false, suggests = false, isPrivate = true, isPassword = true, capitalizes = false))
        assertEquals(Screen.KEYS, screen) // also when it was on the mic already
        reopen()
        assertEquals(Screen.KEYS, screen)
        go(PretendBox(), BoxKind(holdsWriting = false, isNumeric = true))
        reopen()
        assertEquals(Screen.KEYS, screen)
        go(PretendBox(), BoxKind(holdsWriting = false, suggests = false))
        reopen()
        assertEquals(Screen.KEYS, screen)
        go(PretendBox())
        reopen()
        assertEquals(Screen.MIC, screen)
    }

    @Test fun `without a key or the microphone it opens on the keys`() = bench(opensOnMic = true) {
        key = null
        controller.opened() // shown again without going away first
        assertEquals(Screen.KEYS, screen)
        reopen()
        assertEquals(Screen.KEYS, screen)
        key = "sk-test"
        hasMicrophone = false
        reopen()
        assertEquals(Screen.KEYS, screen)
    }

    @Test fun `on the keys, a tap on the strip's Mochi brings it back to the key area, where it listens`() = bench("Hey.", opensOnMic = true) { box ->
        assertTrue(controller.state.status.value.opensOnMic) // so the strip shows Mochi in place of the mic
        controller.showKeys()
        controller.dictation.tapMic()
        assertEquals(Screen.MIC, screen)
        pass(1)
        assertTrue(recorder.isRecording)
        pass(2000)
        controller.dictation.tapMic()
        pass(10)
        assertText("Hey. Hello there.", box)
        assertEquals(Screen.KEYS, screen)
    }

    @Test fun `⌨ while it listens brings the keys, and it goes on listening in the strip`() = bench("Hey.", opensOnMic = true) { box ->
        controller.dictation.tapMic()
        pass(1)
        controller.showKeys()
        assertEquals(Screen.KEYS, screen)
        assertTrue(recorder.isRecording)
        pass(2000)
        controller.dictation.tapMic() // the strip's Mochi finishes
        pass(10)
        assertText("Hey. Hello there.", box)
        assertEquals(Screen.KEYS, screen)
    }

    @Test fun `set to the keys, the strip's mic listens on the keys, as it always did`() = bench(opensOnMic = false) {
        assertFalse(controller.state.status.value.opensOnMic)
        assertEquals(Screen.KEYS, screen)
        controller.dictation.tapMic()
        pass(1)
        assertTrue(recorder.isRecording)
        assertEquals(Screen.KEYS, screen)
    }

    @Test fun `in a box the mic can't help with, the strip's mic listens on the keys`() = bench(opensOnMic = true) {
        go(PretendBox(), BoxKind(holdsWriting = false, suggests = false))
        assertEquals(Screen.KEYS, screen)
        controller.dictation.tapMic()
        pass(1)
        assertEquals(Screen.KEYS, screen)
    }
}
