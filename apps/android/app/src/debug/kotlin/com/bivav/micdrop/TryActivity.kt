package com.bivav.micdrop

import android.os.Bundle
import android.text.InputType
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import androidx.activity.ComponentActivity

/** One box of every kind, to try the keyboard in. Only in debug builds. */
class TryActivity : ComponentActivity() {
    enum class Box(val inputType: Int, val options: Int = EditorInfo.IME_ACTION_UNSPECIFIED) {
        MESSAGE(InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_MULTI_LINE),
        SEARCH(InputType.TYPE_CLASS_TEXT, EditorInfo.IME_ACTION_SEARCH),
        PASSWORD(InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD, EditorInfo.IME_ACTION_DONE),
        EMAIL(InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, EditorInfo.IME_ACTION_NEXT),
        PRIVATE(InputType.TYPE_CLASS_TEXT, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING),
        NUMBER(InputType.TYPE_CLASS_NUMBER),
        NO_TYPE(InputType.TYPE_NULL),
    }

    lateinit var boxes: Map<Box, EditText>
        private set
    lateinit var root: LinearLayout
        private set

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
        }
        boxes = Box.entries.associateWith { kind ->
            EditText(this).apply {
                hint = kind.name
                inputType = kind.inputType
                imeOptions = kind.options or EditorInfo.IME_FLAG_NO_EXTRACT_UI
                isSaveEnabled = false
                root.addView(this)
            }
        }
        setContentView(ScrollView(this).apply { addView(root) })
    }
}
