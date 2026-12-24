package com.bivav.micdrop

import java.io.File
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** With the phone's real Keystore. */
class KeyVaultTest {
    private val folder = File(app.cacheDir, "vault").apply { mkdirs() }
    private val vault = KeyVault(folder, "vault-test")

    @AfterTest fun clean() {
        vault.delete()
        folder.deleteRecursively()
    }

    @Test fun keepsTheKeyEncrypted() {
        vault.save(PretendOpenAI.KEY)
        assertEquals(PretendOpenAI.KEY, KeyVault(folder, "vault-test").read())
        val stored = folder.listFiles()!!.single().readBytes()
        assertFalse("sk-" in stored.decodeToString(), "the key can be read in the file")
    }

    @Test fun savesAnotherKeyAndDeletes() {
        vault.save("first")
        vault.save("second")
        assertEquals("second", vault.read())
        assertTrue(vault.hasKey)
        vault.delete()
        assertNull(vault.read())
        assertFalse(vault.hasKey)
    }

    @Test fun aDamagedFileIsNoKey() {
        vault.save("first")
        folder.listFiles()!!.single().run { writeBytes(readBytes().also { it[it.size - 1] = (it.last() + 1).toByte() }) }
        assertNull(vault.read())
    }
}
