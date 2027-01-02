package com.bivav.micdrop.wear

import android.content.Context
import com.bivav.micdrop.core.WatchAsk
import com.bivav.micdrop.core.WatchLink
import com.bivav.micdrop.core.WatchReply
import com.bivav.micdrop.wear.generated.WearText
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.Wearable
import java.io.IOException
import java.util.concurrent.ExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the watch asks the phone, with its recording (AAC, as [MicRecorder] makes it). */
fun ask(recording: Recording, request: Request) = WatchAsk(isRaw = request.isRaw, language = request.language, seconds = recording.seconds, mimeType = MicRecorder.MIME_TYPE)

/** What the phone answered, as the keyboard shows it. */
fun written(reply: WatchReply): Written = when (reply) {
    is WatchReply.Text -> Written.Text(reply.text)
    WatchReply.NoKey -> Written.Failed(WearText.Keyboard.noKey)
    is WatchReply.Failed -> Written.Failed(reply.message)
}

/**
 * MicDrop on the phone writes it: the recording goes over the watch's link, and the text comes back. Without the phone near, or
 * when the link breaks, it is [Written.PhoneAway] and the watch keeps the recording. See "The phone writes" in
 * `shared/features/wear.md`.
 */
class PhoneWriter(private val context: Context) : Writer {
    override suspend fun write(recording: Recording, request: Request): Written = withContext(Dispatchers.IO) {
        try {
            val phones = Tasks.await(Wearable.getCapabilityClient(context).getCapability(WatchLink.CAPABILITY, CapabilityClient.FILTER_REACHABLE), FIND, TimeUnit.MILLISECONDS)
            val phone = phones.nodes.sortedBy { !it.isNearby }.firstOrNull() ?: return@withContext Written.PhoneAway
            val channels = Wearable.getChannelClient(context)
            val channel = Tasks.await(channels.openChannel(phone.id, WatchLink.PATH), FIND, TimeUnit.MILLISECONDS)
            try {
                coroutineScope {
                    // Reading can't be stopped, but closing the link ends it.
                    val giveUp = launch {
                        delay(WRITES_WITHIN)
                        channels.close(channel)
                    }
                    Tasks.await(channels.getOutputStream(channel)).use { WatchLink.send(ask(recording, request), recording.sound, it) }
                    val reply = Tasks.await(channels.getInputStream(channel)).use { WatchLink.answerFrom(it) }
                    giveUp.cancel()
                    written(reply)
                }
            } finally {
                channels.close(channel)
            }
        } catch (_: IOException) {
            Written.PhoneAway
        } catch (_: ExecutionException) {
            Written.PhoneAway
        } catch (_: TimeoutException) {
            Written.PhoneAway
        }
    }

    private companion object {
        /** Milliseconds to find the phone and reach it. */
        const val FIND = 8_000L

        /** Milliseconds for the phone to write a long dictation: OpenAI, twice. */
        const val WRITES_WITHIN = 150_000L
    }
}
