package com.bivav.micdrop.core

/** Which kind of sound a file from another app is. Its name can be wrong or missing, so its first bytes tell. */
public object SoundFile {
    /** The most OpenAI takes. */
    public const val MOST_BYTES: Long = 25_000_000

    /** As many bytes as [type] looks at. */
    public const val START_LENGTH: Int = 12

    /** Null for a kind that OpenAI doesn't take, or that isn't sound. */
    public fun type(start: ByteArray): String? {
        fun byte(at: Int) = start.getOrNull(at)?.toInt()?.and(0xFF) ?: -1
        fun has(text: String, at: Int = 0) = text.indices.all { byte(at + it) == text[it].code }
        return when {
            has("OggS") -> "audio/ogg"
            // QuickTime and phones' old 3GP look alike, but aren't MP4.
            has("ftyp", at = 4) -> if (has("qt", at = 8) || has("3g", at = 8)) null else "audio/mp4"
            has("RIFF") && has("WAVE", at = 8) -> "audio/wav"
            has("fLaC") -> "audio/flac"
            has("\u001AE\u00DF\u00A3") -> "audio/webm"
            // Without a layer it is AAC.
            has("ID3") || (byte(0) == 0xFF && byte(1) and 0xE0 == 0xE0 && byte(1) and 0x06 != 0) -> "audio/mpeg"
            else -> null
        }
    }

    /** OpenAI goes by the name of the file. */
    internal fun ending(mimeType: String): String =
        listOf("ogg", "wav", "webm", "flac").firstOrNull { it in mimeType } ?: if ("mpeg" in mimeType) "mp3" else "m4a"
}
