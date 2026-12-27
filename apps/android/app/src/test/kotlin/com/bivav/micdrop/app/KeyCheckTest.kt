package com.bivav.micdrop.app

import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest

class KeyCheckTest {
    private val folder = createTempDirectory().toFile()
    private var asked = 0

    @AfterTest fun clean() {
        folder.deleteRecursively()
    }

    /** As after a restart. [answer]: what OpenAI says now. */
    private suspend fun restarted(answer: DictationError? = null) = KeyCheck(File(folder, "refusal"), EmptyCoroutineContext) {
        asked++
        if (answer != null) throw answer
    }.apply { read(hasKey = true) }

    @Test fun onlyARefusalIsAProblemForSetup() = runTest {
        for (error in listOf(DictationError.InvalidKey, DictationError.NoCredit, DictationError.SpendLimit, DictationError.NotAllowed, DictationError.UnsupportedPlace)) {
            val check = restarted(error)
            assertTrue(check.saved().isError)
            assertEquals(check.message(error), check.problem)
        }
        for (error in listOf(DictationError.Offline, DictationError.Timeout, DictationError.Busy, DictationError.Server(500))) {
            val check = restarted(error)
            assertTrue(check.saved().isError)
            assertNull(check.problem, "nobody has to wait for that")
        }
        assertFalse(restarted().saved().isError)
    }

    /** Else setup looks done, until a dictation fails. Credit may have been added meanwhile, so it asks again. */
    @Test fun aRefusedKeyIsStillRefusedAfterARestart() = runTest {
        restarted(DictationError.NoCredit).saved()
        val offline = restarted(DictationError.Offline)
        assertEquals(Strings.KeyEntry.noCredit, offline.problem)
        offline.checkAgain()
        assertEquals(Strings.KeyEntry.noCredit, offline.problem, "nobody knows better")
        restarted(DictationError.InvalidKey).run {
            checkAgain()
            assertEquals(Strings.KeyEntry.rejected, problem)
        }
        restarted().run {
            checkAgain()
            assertNull(problem)
        }
        asked = 0
        restarted().run {
            assertNull(problem)
            checkAgain()
        }
        assertEquals(0, asked, "a key that works isn't asked about again")
    }

    @Test fun withoutAKeyNothingIsRefused() = runTest {
        restarted(DictationError.NoCredit).saved()
        restarted().read(hasKey = false)
        assertNull(restarted().problem)
    }

    /** Deleted, or replaced, while OpenAI was still thinking about the one before. */
    @Test fun anAnswerAboutAnotherKeySaysNothing() = runTest {
        val answer = CompletableDeferred<Unit>()
        val check = KeyCheck(File(folder, "refusal"), EmptyCoroutineContext) {
            answer.await()
            throw DictationError.InvalidKey
        }
        val saving = launch { check.saved() }
        testScheduler.runCurrent()
        assertTrue(check.isChecking)
        check.deleted()
        assertFalse(check.isChecking)
        answer.complete(Unit)
        saving.join()
        assertNull(check.problem)
    }
}
