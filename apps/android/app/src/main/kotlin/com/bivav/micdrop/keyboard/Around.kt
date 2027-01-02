package com.bivav.micdrop.keyboard

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.PowerManager

/** What else the phone does, for a keyboard that listens by itself. */
interface Around {
    /** It rings, or somebody is on the phone. */
    val isCalling: Boolean get() = false

    /** Another app has the microphone. The keyboard would take it away from it. */
    val isRecorded: Boolean get() = false

    /** Music or a video plays. The microphone would hear that, too. */
    val isPlaying: Boolean get() = false

    /** The phone makes any sound but the clicks of its keys: it plays something, rings, or a message came. */
    val isMakingSound: Boolean get() = false
    val isScreenOn: Boolean get() = true
}

class PhoneAround(context: Context) : Around {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val power = context.getSystemService(PowerManager::class.java)

    override val isCalling get() = audio.mode != AudioManager.MODE_NORMAL
    override val isRecorded get() = audio.activeRecordingConfigurations.any { it.clientAudioSource != HOTWORD }
    override val isPlaying get() = audio.isMusicActive
    override val isMakingSound
        get() = audio.activePlaybackConfigurations.any { it.audioAttributes.usage != AudioAttributes.USAGE_ASSISTANCE_SONIFICATION }
    override val isScreenOn get() = power.isInteractive

    companion object {
        /** "Hey Google" waits for its name all day. Android has no public name for that. */
        const val HOTWORD = 1999
    }
}
