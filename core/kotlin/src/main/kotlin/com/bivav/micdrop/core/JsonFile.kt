package com.bivav.micdrop.core

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

/**
 * One value in a JSON file. A file is written whole or not at all, and two threads changing the same file take turns,
 * also when they use different [JsonFile]s for it.
 */
internal class JsonFile<T>(
    private val file: File,
    private val serializer: KSerializer<T>,
    /** Whether a damaged one is set aside, not written over: what is in it took long to collect. */
    private val keepsDamaged: Boolean = false,
) {
    private val lock = locks.getOrPut(file.absolutePath) { Any() }

    /** Null when there is no file, or it is damaged. */
    fun read(): T? = try {
        value()
    } catch (_: IOException) {
        null // it couldn't be set aside
    }

    private fun value(): T? = synchronized(lock) {
        try {
            json.decodeFromString(serializer, file.readText())
        } catch (_: IOException) {
            null
        } catch (_: SerializationException) {
            if (keepsDamaged) setAside(file)
            null
        }
    }

    /** @throws IOException when it can't be written, or a damaged one can't be set aside. */
    fun update(change: (T?) -> T): T = synchronized(lock) { change(value()).also(::write) }

    fun delete() {
        synchronized(lock) {
            file.delete()
            if (keepsDamaged) deleteDamaged(file)
        }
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

        /** `clips.json` becomes `clips.damaged-<UUID>.json`. It holds the same private things, so it goes when they are cleared. */
        fun setAside(file: File) {
            val aside = File(file.parentFile, "${damagedPrefix(file)}${UUID.randomUUID()}.json")
            if (!file.renameTo(aside)) throw IOException("Can't set ${file.name} aside")
        }

        /** Those of [file], or only the ones last written before [time]. */
        fun deleteDamaged(file: File, time: Long = Long.MAX_VALUE) {
            val all = file.parentFile?.listFiles().orEmpty()
            for (other in all) if (other.name.startsWith(damagedPrefix(file)) && other.lastModified() < time) other.delete()
        }

        fun hasDamaged(file: File): Boolean = file.parentFile?.list().orEmpty().any { it.startsWith(damagedPrefix(file)) }

        private fun damagedPrefix(file: File) = "${file.nameWithoutExtension}.damaged-"
    }
}
