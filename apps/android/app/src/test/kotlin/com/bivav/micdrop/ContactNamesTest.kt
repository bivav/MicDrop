package com.bivav.micdrop

import kotlin.test.Test
import kotlin.test.assertEquals

class ContactNamesTest {
    @Test fun `each word of a name counts on its own, once, as it is written`() =
        assertEquals(listOf("Anna", "Maria", "McDonald", "O'Neil"), ContactNames.words(listOf("Anna Maria", "McDonald", "anna", "O'Neil")))

    @Test fun `initials, numbers and signs are no names`() =
        assertEquals(listOf("Pasang", "Lee-Smith", "José"), ContactNames.words(listOf("Pasang (Work)".replace("Work", "2"), "J.", "Lee-Smith 🏠", "José", "+977 980", "")))
}
