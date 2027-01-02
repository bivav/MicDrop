package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Strings

/**
 * What a favourite of the clipboard is, so that "enter my address" finds it without a name. Found on the phone, by the rules in
 * `shared/features/orders.md`.
 */
public enum class SavedKind(public val title: String, private val called: Set<String>) {
    ADDRESS(Strings.Clipboard.address, setOf("address", "adress", "pata", "thegana", "पता", "ठेगाना", "एड्रेस")),
    PHONE(Strings.Clipboard.phone, setOf("phone", "mobile", "cell", "whatsapp", "contact", "फोन", "फ़ोन", "मोबाइल")),
    EMAIL(Strings.Clipboard.email, setOf("email", "mail", "gmail", "ईमेल", "इमेल")),
    LINK(Strings.Clipboard.link, setOf("link", "website", "site", "url", "लिंक")),
    UPI(Strings.Clipboard.upi, setOf("upi", "vpa")),
    BANK(Strings.Clipboard.bank, setOf("bank", "account", "ifsc", "बैंक")),
    PAN(Strings.Clipboard.pan, setOf("pan")),
    GST(Strings.Clipboard.gst, setOf("gst", "gstin"));

    /** "Home address": what a text is called that was asked for in these words. */
    internal fun name(about: List<String>): String {
        val title = title.split(" ").joinToString(" ") { if (it == it.uppercase()) it else it.lowercase() }
        return SpokenOrder.capitalized((about + title).joinToString(" "))
    }

    public companion object {
        /** In UTF-16 units. Longer ones, and those with more in them than one thing, are none. */
        internal const val LONGEST: Int = 300

        private val label = Regex("""^\p{L}[\p{L}\p{M} -]{1,29}:\s+""") // "Email: …"
        private val gst = Regex("""[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9]Z[A-Z0-9]""")
        private val pan = Regex("""[A-Z]{5}[0-9]{4}[A-Z]""")
        private val email = Regex("""[^\s@]+@[^\s@]+\.[^\s@]+""")
        private val upi = Regex("""[A-Za-z0-9._\-]{2,}@[A-Za-z]{2,}""")
        private val link = Regex("""(?:https?://|www\.)[^\s.]+\.\S+""", RegexOption.IGNORE_CASE)
        private val phone = Regex("""\+?[0-9][0-9 ()\-.]*""")
        private val branch = Regex("""(?<![\p{L}\p{N}])[A-Z]{4}0[A-Z0-9]{6}(?![\p{L}\p{N}])""") // IFSC
        private val account = Regex("""(?<![\p{L}\p{N}])(?:account|a/c)(?![\p{L}\p{N}])[^0-9]{0,20}[0-9][0-9 ]{7,}""", RegexOption.IGNORE_CASE)

        public fun of(text: String): SavedKind? {
            if (text.length > LONGEST) return null
            val whole = text.trimmed()
            val inside = whole.replaceFirst(label, "")
            return when {
                inside.isEmpty() -> null
                gst.matches(inside) -> GST
                pan.matches(inside) -> PAN
                email.matches(inside) -> EMAIL
                upi.matches(inside) -> UPI
                link.matches(inside) -> LINK
                // Fewer digits may be a date or an order.
                phone.matches(inside) -> PHONE.takeIf { inside.count { it in '0'..'9' } in (if (inside.startsWith("+")) 7 else 9)..15 }
                branch.containsMatchIn(inside) || account.containsMatchIn(inside) -> BANK
                AddressText.isOne(whole) || AddressText.isOne(inside) -> ADDRESS
                else -> null
            }
        }

        /** As it is called in an order, and where in it. "email" comes before "address": an email address is an email. */
        internal fun said(words: List<String>): Pair<SavedKind, Int>? {
            for (kind in listOf(EMAIL, UPI, BANK, PAN, GST, PHONE, LINK, ADDRESS)) {
                val place = words.indexOfFirst { it in kind.called }
                if (place >= 0) return kind to place
            }
            return null
        }
    }
}

/** A favourite, as an order can ask for it. */
public class SavedText(public val clip: Clip) {
    /** The words at its start, in their order and not, and all of them without spaces. */
    internal val start: List<String> = ClipList.nameWords(clip.text.takeCharacters(SavedKind.LONGEST))
    internal val words: Set<String> = start.toSet()
    private val run = start.joinToString("")
    internal val name: List<String> = clip.name?.let(ClipList::nameWords).orEmpty()

    public val kind: SavedKind? = SavedKind.of(clip.text) ?: SavedKind.said(name)?.first

    /** What OpenAI is told about it, when the order isn't clear on the phone: its name, or what it is. Never the text. */
    internal val label: String? get() = clip.name ?: kind?.title

    /** Neither its text nor a name says what it is. */
    public val isUnknown: Boolean get() = kind == null && clip.name == null

    /** "my LinkedIn", "my Wi-Fi": said about a text that has these words in it. */
    internal fun has(said: List<String>): Boolean {
        val together = said.joinToString("")
        return said.isNotEmpty() && (said.all { it in words || it in name } || together.characterCount > 3 && together in run)
    }

    public companion object {
        public fun labels(texts: List<SavedText>): List<String> = texts.mapNotNull { it.label }.distinct().sorted()
    }
}
