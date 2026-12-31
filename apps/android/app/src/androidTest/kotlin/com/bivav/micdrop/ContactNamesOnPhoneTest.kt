package com.bivav.micdrop

import android.Manifest
import android.content.Context
import android.os.ParcelFileDescriptor
import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.keyboard.Shortcut
import kotlin.test.Test
import kotlin.test.assertTrue

/** Reads the phone's own contacts, as the keyboard does. The shell adds one: MicDrop can only read them. */
class ContactNamesOnPhoneTest {
    private val automation = InstrumentationRegistry.getInstrumentation().uiAutomation

    private fun shell(command: String) =
        ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(command)).use { it.readBytes().decodeToString() }

    @Test fun readsThemAndNoticesANewOne() {
        automation.grantRuntimePermission(app.packageName, Manifest.permission.READ_CONTACTS)
        val names = ContactNames(app, app.getSharedPreferences("test-contacts-phone", Context.MODE_PRIVATE))
        val isThere = { names.shortcuts().map(Shortcut::text).containsAll(listOf("Testpasang", "Testgurung")) }
        assertTrue(!isThere())
        val before = shell("content query --uri content://com.android.contacts/raw_contacts --projection _id")
        shell("content insert --uri content://com.android.contacts/raw_contacts --bind account_type:s:micdrop.test --bind account_name:s:micdrop.test")
        val id = Regex("_id=(\\d+)").findAll(shell("content query --uri content://com.android.contacts/raw_contacts --projection _id"))
            .map { it.groupValues[1] }.first { "_id=$it\n" !in before + "\n" }
        try {
            shell("content insert --uri content://com.android.contacts/data --bind raw_contact_id:i:$id --bind mimetype:s:vnd.android.cursor.item/name --bind data2:s:Testpasang --bind data3:s:Testgurung")
            val end = System.currentTimeMillis() + 8000
            while (!isThere() && System.currentTimeMillis() < end) Thread.sleep(100)
            assertTrue(isThere(), "it wasn't noticed")
            names.turn(false)
            assertTrue(names.shortcuts().isEmpty())
            names.turn(true)
            assertTrue(isThere())
        } finally {
            shell("content delete --uri content://com.android.contacts/raw_contacts/$id")
        }
    }
}
