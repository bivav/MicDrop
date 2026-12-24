package com.bivav.micdrop

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.File
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The user's OpenAI key, encrypted with a key that never leaves the phone's secure hardware (Android Keystore). The file
 * is in a folder only this app can read and that is never backed up. The key is never logged.
 */
class KeyVault(directory: File, private val alias: String = "openai-key") {
    private val file = File(directory, "openai-key")

    val hasKey: Boolean get() = file.exists()

    /** Null when there is none, or it can't be decrypted any more (Android dropped its key): then it has to be entered again. */
    fun read(): String? = synchronized(lock) {
        if (!file.exists()) return null
        try {
            val stored = file.readBytes()
            if (stored.size <= NONCE) return null
            val cipher = Cipher.getInstance(CIPHER)
            cipher.init(Cipher.DECRYPT_MODE, secret() ?: return null, GCMParameterSpec(TAG, stored, 0, NONCE))
            cipher.doFinal(stored, NONCE, stored.size - NONCE).decodeToString()
        } catch (_: GeneralSecurityException) {
            null
        } catch (_: IOException) {
            null
        }
    }

    /** @throws IOException when it can't be saved */
    fun save(key: String): Unit = synchronized(lock) {
        try {
            val cipher = Cipher.getInstance(CIPHER)
            cipher.init(Cipher.ENCRYPT_MODE, secret() ?: newSecret())
            val next = File(file.path + ".new")
            next.writeBytes(cipher.iv + cipher.doFinal(key.encodeToByteArray()))
            if (!next.renameTo(file)) throw IOException("Can't replace the key")
        } catch (error: GeneralSecurityException) {
            throw IOException(error)
        }
    }

    /** @throws IOException when it is still there */
    fun delete(): Unit = synchronized(lock) {
        if (file.exists() && !file.delete()) throw IOException("Can't delete the key")
        try {
            store().deleteEntry(alias)
        } catch (_: GeneralSecurityException) {
            // What it encrypted is gone, so it is worth nothing.
        }
    }

    private fun store() = KeyStore.getInstance(PROVIDER).apply { load(null) }

    private fun secret(): SecretKey? = store().getKey(alias, null) as SecretKey?

    private fun newSecret(): SecretKey = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER).run {
        init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        generateKey()
    }

    private companion object {
        const val PROVIDER = "AndroidKeyStore"
        const val CIPHER = "AES/GCM/NoPadding"

        /** In bytes, and what Android's cipher makes. */
        const val NONCE = 12

        /** In bits. */
        const val TAG = 128
        val lock = Any()
    }
}
