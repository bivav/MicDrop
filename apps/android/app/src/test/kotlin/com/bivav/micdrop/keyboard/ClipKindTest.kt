package com.bivav.micdrop.keyboard

import kotlin.test.Test
import kotlin.test.assertEquals

/** The same as testWhatATextIs on the iPhone. */
class ClipKindTest {
    @Test fun `what a text is`() {
        for (text in listOf("Meeting moved to 3 pm on Friday", "a\nb", "https://example.com and more")) assertEquals(ClipKind.Text, ClipKind.of(text), text)
        for (text in listOf("Gate 14", "2026-12-26", " 48213 ")) assertEquals(ClipKind.Short, ClipKind.of(text), text)
        assertEquals(ClipKind.Link("example.com", "/menu?table=4"), ClipKind.of("https://www.example.com/menu?table=4"))
        for (text in listOf("https://example.com/", "http://example.com:8080", "www.example.com")) {
            assertEquals(ClipKind.Link("example.com", ""), ClipKind.of(text), text)
        }
        assertEquals(ClipKind.Email, ClipKind.of("sam@example.com"))
        for (text in listOf("+977 1 555 0142", "984-155-0142")) assertEquals(ClipKind.Phone, ClipKind.of(text), text)
        assertEquals(ClipKind.Color(0xFF5C8A), ClipKind.of("#FF5C8A")) // not in shared/design: the copied colour itself
    }
}
