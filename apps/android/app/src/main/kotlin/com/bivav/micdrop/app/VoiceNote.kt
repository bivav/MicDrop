package com.bivav.micdrop.app

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import com.bivav.micdrop.core.SoundFile
import java.io.File
import java.io.IOException

/** A sound file from another app, copied to be read. [file] has to be deleted. */
class VoiceNote private constructor(val file: File, val mimeType: String, val seconds: Double) {
    class Unreadable : IOException()
    class TooBig : IOException()

    companion object {
        /** @throws Unreadable @throws TooBig @throws IOException */
        fun read(context: Context, from: Uri): VoiceNote {
            val copy = File.createTempFile("voice-note", null, context.cacheDir)
            try {
                // The other app may have stopped, or have taken back that it can be read.
                val sound = try { context.contentResolver.openInputStream(from) } catch (_: SecurityException) { null } ?: throw Unreadable()
                sound.use { input ->
                    copy.outputStream().use { output ->
                        val part = ByteArray(64 * 1024)
                        var size = 0L
                        while (true) {
                            val count = input.read(part).takeIf { it >= 0 } ?: break
                            size += count
                            if (size > SoundFile.MOST_BYTES) throw TooBig()
                            output.write(part, 0, count)
                        }
                    }
                }
                val start = copy.inputStream().use { input -> ByteArray(SoundFile.START_LENGTH).also { input.read(it) } }
                return VoiceNote(copy, SoundFile.type(start) ?: throw Unreadable(), seconds(copy))
            } catch (error: IOException) {
                copy.delete()
                throw error
            }
        }

        private fun seconds(file: File): Double {
            val sound = MediaMetadataRetriever()
            try {
                sound.setDataSource(file.path)
                if (sound.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == null) throw Unreadable()
                return (sound.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0) / 1000.0
            } catch (_: RuntimeException) {
                throw Unreadable()
            } finally {
                sound.release()
            }
        }
    }
}
