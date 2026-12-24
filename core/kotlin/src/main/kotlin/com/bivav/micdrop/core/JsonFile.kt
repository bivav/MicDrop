package com.bivav.micdrop.core

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

/**
 * One value in a JSON file. A file is written whole or not at all, and two threads changing the same file take turns,
 * also when they use different [JsonFile]s for it.
 */
internal class JsonFile<T>(private val file: File, private val serializer: KSerializer<T>) {
    private val lock = locks.getOrPut(file.absolutePath) { Any() }

    /** Null when there is no file, or it is damaged. */
    fun read(): T? = synchronized(lock) {
        try {
            json.decodeFromString(serializer, file.readText())
        } catch (_: IOException) {
            null
        } catch (_: SerializationException) {
            null
        }
    }

    /** @throws IOException when it can't be written. */
    fun update(change: (T?) -> T): T = synchronized(lock) { change(read()).also(::write) }

    fun delete() {
        synchronized(lock) { file.delete() }
    }

    private fun write(value: T) {
        file.parentFile?.mkdirs()
        writeWhole(file, json.encodeToString(serializer, value))
    }

    companion object {
        val json = Json { ignoreUnknownKeys = true }
        private val locks = ConcurrentHashMap<String, Any>()

        /** Through a second file, so a crash halfway leaves the old one. */
        fun writeWhole(file: File, text: String) {
            val next = File(file.path + ".new")
            FileOutputStream(next).use {
                it.write(text.encodeToByteArray())
                it.fd.sync()
            }
            if (!next.renameTo(file)) throw IOException("Can't replace ${file.name}")
        }
    }
}
