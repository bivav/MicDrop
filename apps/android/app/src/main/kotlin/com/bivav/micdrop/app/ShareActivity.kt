package com.bivav.micdrop.app

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.core.content.IntentCompat
import com.bivav.micdrop.MicDropApplication
import com.bivav.micdrop.core.generated.Strings
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * MicDrop among the apps that a sound file can be shared to: see `shared/features/voice-notes.md`. Nothing of it is on the
 * screen: it saves the file, says so and goes, back to the other app. The keyboard writes it down.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as MicDropApplication
        val sounds = sounds(intent)
        // Not over before all are copied: then the other app takes back that they can be read.
        app.scope.launch {
            Toast.makeText(app, save(app, sounds) ?: Strings.VoiceNote.saved, Toast.LENGTH_LONG).show()
            finish()
        }
    }

    /** Only what another app hands out, never a path to one of MicDrop's own files. */
    private fun sounds(intent: Intent): List<Uri> = when (intent.action) {
        Intent.ACTION_SEND -> listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
        Intent.ACTION_SEND_MULTIPLE -> IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
        else -> emptyList()
    }.filter { it.scheme == ContentResolver.SCHEME_CONTENT }

    /** What to tell. Null when all of them are saved. */
    private suspend fun save(app: MicDropApplication, sounds: List<Uri>): String? = withContext(Dispatchers.IO) {
        var problem = if (sounds.isEmpty()) Strings.VoiceNote.cannotRead else null
        for (sound in sounds) {
            try {
                val note = VoiceNote.read(app, sound)
                try {
                    app.history.addVoiceNote(note.file, note.mimeType, note.seconds, System.currentTimeMillis())
                } finally {
                    note.file.delete()
                }
            } catch (_: VoiceNote.Unreadable) {
                problem = Strings.VoiceNote.cannotRead
            } catch (_: VoiceNote.TooBig) {
                problem = Strings.VoiceNote.tooBig
            } catch (_: IOException) {
                problem = Strings.VoiceNote.notSaved
            }
        }
        problem
    }
}
