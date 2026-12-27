package com.bivav.micdrop.app

import android.Manifest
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
        setContent { MicDropTheme { AppScreens(model, phone) } }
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
