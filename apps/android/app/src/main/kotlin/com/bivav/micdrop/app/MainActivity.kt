package com.bivav.micdrop.app

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.bivav.micdrop.MicDropApplication

class MainActivity : ComponentActivity() {
    private val model get() = (application as MicDropApplication).model
    private val microphone = registerForActivityResult(ActivityResultContracts.RequestPermission()) { model.microphoneAnswered(this) }

    private val contacts = registerForActivityResult(ActivityResultContracts.RequestPermission()) { model.contactsAnswered(this) }

    /** How often the keyboard has asked for Settings. */
    private var asked by mutableIntStateOf(0)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Not when the phone is turned, or when it is opened again from the recent apps: Android repeats the question then.
        if (savedInstanceState == null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) answer(intent)
        enableEdgeToEdge()
        // What was said doesn't show among the recent apps.
        setRecentsScreenshotEnabled(false)
        val phone = PhoneSettings(
            turnOnKeyboard = { open(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)) },
            chooseKeyboard = { getSystemService(InputMethodManager::class.java).showInputMethodPicker() },
            allowMicrophone = {
                if (model.setup.isMicrophoneBlocked) openPermissions() else microphone.launch(Manifest.permission.RECORD_AUDIO)
            },
            allowContacts = { if (model.contacts.isBlocked) openPermissions() else contacts.launch(Manifest.permission.READ_CONTACTS) },
        )
        setContent { MicDropTheme { AppScreens(model, phone, asked = asked) } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        answer(intent)
    }

    private fun answer(intent: Intent) {
        if (intent.getBooleanExtra(SETTINGS, false)) asked++
    }

    private fun open(settings: Intent) = startActivity(settings)

    private fun openPermissions() = open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))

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

    companion object {
        private const val SETTINGS = "settings"

        /** Opens the app on its Settings. The same as its icon otherwise, or Android would open the app a second time for that. */
        fun settings(context: Context): Intent = Intent.makeMainActivity(ComponentName(context, MainActivity::class.java)).putExtra(SETTINGS, true)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    }
}

/** What Android does: its settings, its list of keyboards and its questions. */
class PhoneSettings(val turnOnKeyboard: () -> Unit, val chooseKeyboard: () -> Unit, val allowMicrophone: () -> Unit, val allowContacts: () -> Unit = {})
