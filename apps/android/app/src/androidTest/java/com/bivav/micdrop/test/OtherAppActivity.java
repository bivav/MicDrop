package com.bivav.micdrop.test;

import android.app.Activity;
import android.os.Bundle;
import android.widget.EditText;

/**
 * Stands in for somebody else's app: Android runs it as another app than MicDrop, with no rights to the microphone.
 * In Java, because its process has no Kotlin library.
 */
public class OtherAppActivity extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        EditText box = new EditText(this);
        box.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
        setContentView(box);
        box.requestFocus();
        getWindow().setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE);
    }
}
