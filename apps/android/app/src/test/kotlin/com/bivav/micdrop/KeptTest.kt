package com.bivav.micdrop

import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.SettingsStore
import java.io.File
import java.nio.file.Files
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals

class KeptTest {
    private val root = Files.createTempDirectory("kept").toFile()
    private val old = File(root, "no_backup").apply { mkdirs() }
    private val new = File(root, "files/kept")

    @AfterTest fun clean() {
        root.deleteRecursively()
    }

    @Test fun `what an older version kept moves along, and the key and the clipboard stay`() {
        val record = File(old, "history").apply { mkdirs() }
        File(record, "records.json").writeText("[]")
        File(record, "audio").mkdirs()
        File(record, "audio/one.ogg").writeText("sound")
        SettingsStore(old).update { it.copy(maxRecordingSeconds = 30) }
        LearnedWordsStore(old).learn("timi k gardai", isComplete = true)
        for (name in listOf("learned-words.damaged-1.json", "openai-key", "clips.json", "key-refusal")) File(old, name).writeText(name)

        Kept.folder(old, new)
        assertEquals("sound", File(new, "history/audio/one.ogg").readText())
        assertEquals(30, SettingsStore(new).load().maxRecordingSeconds)
        assertEquals(3, LearnedWordsStore(new).load().count)
        assertEquals("learned-words.damaged-1.json", File(new, "learned-words.damaged-1.json").readText())
        assertEquals(setOf("openai-key", "clips.json", "key-refusal"), old.list()!!.toSet())
        Kept.folder(old, new) // every start
        assertEquals("sound", File(new, "history/audio/one.ogg").readText())
    }

    @Test fun `nothing is written over`() {
        for ((folder, text) in listOf(old to "old", new.apply { mkdirs() } to "new")) File(folder, "settings.json").writeText(text)
        Kept.folder(old, new)
        assertEquals("new", File(new, "settings.json").readText())
        assertEquals("old", File(old, "settings.json").readText())
    }

    @Test fun `backups hold that folder, and nothing else`() {
        val rules = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File("src/main/res/xml/backup_rules.xml")).documentElement
        for (kind in listOf("cloud-backup", "device-transfer")) {
            val parts = rules.getElementsByTagName(kind).item(0).childNodes.let { all -> List(all.length, all::item) }.filter { it.nodeName != "#text" && it.nodeName != "#comment" }
            assertEquals(listOf("include file ${Kept.FOLDER}"), parts.map { "${it.nodeName} ${it.attributes.getNamedItem("domain").nodeValue} ${it.attributes.getNamedItem("path").nodeValue}" })
        }
        val cloud = rules.getElementsByTagName("cloud-backup").item(0)
        assertEquals("true", cloud.attributes.getNamedItem("disableIfNoEncryptionCapabilities").nodeValue)
    }
}
