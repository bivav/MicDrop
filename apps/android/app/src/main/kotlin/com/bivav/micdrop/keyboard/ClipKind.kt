package com.bivav.micdrop.keyboard

/** What a copied text is, which decides how its card looks. Only looked at, never opened or loaded. */
sealed interface ClipKind {
    data object Text : ClipKind

    /** A few words or a number: large. */
    data object Short : ClipKind
    data class Link(val site: String, val rest: String) : ClipKind
    data object Email : ClipKind
    data object Phone : ClipKind
    data class Color(val rgb: Int) : ClipKind

    companion object {
        private val link = Regex("""(?:(https?)://|(?=www\.))([^\s/?#:@]+\.[^\s/?#:@]+)(?::\d+)?([/?#]\S*)?""", RegexOption.IGNORE_CASE)
        private val email = Regex("""[^\s@]+@[^\s@]+\.[^\s@]+""")
        private val color = Regex("#([0-9A-Fa-f]{6})")
        private val phone = Regex("""\+?[0-9][0-9 ()\-.]*""")
        private const val LONGEST_SHORT = 14

        fun of(text: String): ClipKind {
            val words = text.trim()
            if (words.any { it == '\n' || it == '\r' }) return Text
            link.matchEntire(words)?.let {
                val site = it.groupValues[2]
                return Link(if (site.startsWith("www.", ignoreCase = true)) site.drop(4) else site, it.groupValues[3].takeIf { rest -> rest != "/" }.orEmpty())
            }
            if (email.matches(words)) return Email
            color.matchEntire(words)?.let { return Color(it.groupValues[1].toInt(16)) }
            if (phone.matches(words)) {
                val digits = words.count(Char::isDigit)
                if (digits <= 15 && digits >= if (words.startsWith("+")) 7 else 9) return Phone // fewer may be a date or an order
            }
            return if (words.codePointCount(0, words.length) <= LONGEST_SHORT) Short else Text
        }
    }
}
