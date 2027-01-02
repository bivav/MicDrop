package com.bivav.micdrop

import com.bivav.micdrop.core.WatchLink
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.ChannelClient
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import java.io.IOException
import java.util.concurrent.ExecutionException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/**
 * MicDrop on the watch sends a recording, and this writes it as a dictation on the phone ([MicDropApplication.watchWriting]) and
 * sends the text back. The key stays here. See "The phone writes" in `shared/features/wear.md`.
 */
class WatchListener : WearableListenerService() {
    override fun onChannelOpened(channel: ChannelClient.Channel) {
        if (channel.path != WatchLink.PATH) return
        val app = application as MicDropApplication
        val channels = Wearable.getChannelClient(this)
        app.scope.launch(Dispatchers.IO) {
            try {
                val input = Tasks.await(channels.getInputStream(channel))
                val (ask, sound) = WatchLink.receive(input)
                val reply = app.watchWriting.write(ask, sound)
                Tasks.await(channels.getOutputStream(channel)).use { WatchLink.answer(reply, it) }
                input.close()
            } catch (_: IOException) {
                // The watch went away, or it wasn't MicDrop's. The watch keeps its recording, and tries again.
            } catch (_: ExecutionException) {
            } finally {
                channels.close(channel)
            }
        }
    }
}
