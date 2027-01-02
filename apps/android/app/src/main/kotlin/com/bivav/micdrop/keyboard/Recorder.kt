package com.bivav.micdrop.keyboard

import java.io.File
import java.io.IOException

/** The microphone. */
interface Recorder {
    /** Of the file it makes. [isLive]: the sound is handed out as well. */
    fun mimeType(isLive: Boolean): String

    /**
     * Records into [file], which holds what was said so far at any moment. [onStopped]: Android took the microphone away
     * (a call, or another app), and nothing more is heard. [onSound] gets the sound while it is said, as a `LiveLine` wants it, on
     * a thread of its own.
     * @throws IOException when the microphone can't be used
     */
    suspend fun start(file: File, onSound: ((ByteArray) -> Unit)?, onStopped: () -> Unit): Recording

    /**
     * Only hands the sound out while it comes, and keeps nothing of it. Another app that begins to record gets the microphone, too. The
     * rest is as above.
     * @throws IOException when the microphone can't be used
     */
    suspend fun listen(onSound: (ByteArray) -> Unit, onStopped: () -> Unit): Recording

    /**
     * Writes the recording [wav] into [small] as something much smaller, which is at OpenAI sooner on a slow connection. Returns what
     * that is, or null when this phone can't.
     */
    fun shrink(wav: File, small: File): String? = null
}

interface Recording {
    /** How loud it was since the last time this was asked, 0 to 1. */
    suspend fun level(): Float

    /** Returns once the file is complete. */
    suspend fun stop()
}
