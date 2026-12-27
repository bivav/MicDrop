package com.bivav.micdrop.app

import android.Manifest
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.IntentCompat
import com.bivav.micdrop.MicDropApplication

class MainActivity : ComponentActivity() {
    private val model get() = (application as MicDropApplication).model
    private val microphone = registerForActivityResult(ActivityResultContracts.RequestPermission()) { model.microphoneAnswered(this) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // What was said doesn't show among the recent apps.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) setRecentsScreenshotEnabled(false)
        else window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val phone = PhoneSettings(
            turnOnKeyboard = { open(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)) },
            chooseKeyboard = { getSystemService(InputMethodManager::class.java).showInputMethodPicker() },
            allowMicrophone = {
                if (model.setup.isMicrophoneBlocked) {
                    open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
                } else {
                    microphone.launch(Manifest.permission.RECORD_AUDIO)
                }
            },
        )
        setContent { MicDropTheme { AppScreens(model, phone, voiceNote, problem) { problem = null } } }
        // Android makes the screen again when the phone is turned, with the same intent.
        if (savedInstanceState == null) take(intent)
    }

    /** The voice note this screen was opened with, once it is in History. Another MicDrop screen may be open behind it. */
    private var voiceNote by mutableStateOf<String?>(null)

    /** Why it couldn't be opened. */
    private var problem by mutableStateOf<String?>(null)

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        take(intent)
    }

    private fun take(intent: Intent) {
        if (intent.action != Intent.ACTION_SEND) return
        // Only what another app hands out, never a path to one of MicDrop's own files.
        val sound = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)?.takeIf { it.scheme == ContentResolver.SCHEME_CONTENT }
        model.take(sound, { voiceNote = it }) { problem = it }
    }

    private fun open(settings: Intent) = startActivity(settings)

    override fun onStart() {
        super.onStart()
        model.tidyHistory()
        model.checkKeyAgain()
    }

    /** Also after Android's list of keyboards, which only covers the app. */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) model.refresh(this)
    }
}

/** What setup opens. */
class PhoneSettings(val turnOnKeyboard: () -> Unit, val chooseKeyboard: () -> Unit, val allowMicrophone: () -> Unit)
