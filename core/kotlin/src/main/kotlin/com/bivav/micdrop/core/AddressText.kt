package com.bivav.micdrop.core

/** Whether a text is an address, as people write them in India, Nepal and elsewhere. The same rules as on the iPhone. */
internal object AddressText {
    fun isOne(text: String): Boolean {
        if (!text.hasLetter() || text.any { it in "?!%" } || time.containsMatchIn(text)) return false
        // "My address is …", "Home address: …" say it themselves.
        label.matchAt(text, 0)?.let { return text.substring(it.range.last + 1).hasLetter() }
        return isOneWithout(text.replaceFirst(whose, ""))
    }

    private fun isOneWithout(text: String): Boolean {
        val words = ClipList.nameWords(text)
        if (words.any { it in sentence }) return false

        fun count(isOne: (String) -> Boolean) = words.filter(isOne).distinct().size
        val places = count { word -> word in streets || streetEndings.any { word.endsWith(it) } } + if (way.containsMatchIn(text)) 1 else 0
        val areas = count { word -> word in regions || word.characterCount > 5 && endings.any { word.endsWith(it) } }
        val near = count { it in besides }
        // "141401", "Lalitpur 44700", "75001 Paris", and "Baneshwor-10".
        val codes = listOf(postcode.containsMatchIn(text) || postcodeOfTown.containsMatchIn(text), ward.containsMatchIn(text)).count { it }
        val clues = places + areas + near + codes
        return when {
            // It begins with the number of a house.
            words.first() in houses && text.characters().any { it.isNumber() } -> clues > 0
            number.matchesAt(text, 0) -> places > 0 || near > 1 || codes > 0 && areas > 0 || numberAlone.matchesAt(text, 0) && near > 0 && areas > 0
            places > 0 -> clues > 1
            else -> codes > 0 && clues > 1 && text.splitWhere { it == ',' || it.isNewline() }.size > 1
        }
    }

    private fun String.hasLetter() = characters().any { it.isLetter() }

    /** What a word can't go on with. `\b` knows only English letters on some systems. */
    private const val START = """(?<![\p{L}\p{M}\p{N}])"""
    private const val END = """(?![\p{L}\p{M}\p{N}])"""

    private val time = Regex("""[0-9] ?[ap]\.?m$END""", RegexOption.IGNORE_CASE)
    private val label = Regex(
        """(?:(?:my|our|home|house|office|work|current|permanent|full|delivery|shipping|postal) +)*address(?: +is$END|\s*[:\-–\n]|(?= *[0-9#]))\s*""",
        RegexOption.IGNORE_CASE,
    )
    private val whose = Regex("""^(?:my |our )?(?:home|office|work|shop)$END[\s:,\-–]+""", RegexOption.IGNORE_CASE)
    private val postcode = Regex("""$START[1-9][0-9]{2} ?[0-9]{3}$END""")
    private val postcodeOfTown = Regex("""$START\p{Lu}\p{L}+[ \-–]+[0-9]{5}$END|$START[0-9]{5} \p{Lu}\p{L}+""")
    private val ward = Regex("""$START\p{L}{3,}-[0-9]{1,2}$END""")
    private val number = Regex("""#? ?(?:\p{Lu}-?)?[0-9]+""")
    private val numberAlone = Regex("""#? ?(?:\p{Lu}-?)?[0-9]+ *,""")

    /** "88 Example Way, Seattle": everyday words, so only after a number and a name, with a town behind them. */
    private val way = Regex(
        """$START[0-9]+[A-Za-z]?(?:[/\-][0-9]+)? (?:\p{Lu}[\p{L}'’.]* ){1,4}""" +
            """(?:Drive|Dr|Court|Ct|Close|Square|Sq|Terrace|Boulevard|Blvd|Place|Pl|Way|Crescent|Loop|Parkway|Pkwy|Circle|Highway|Hwy|Gardens|Layout|Cross)\.?\s*[,\n]\s*\p{Lu}""",
    )

    private val streets = setOf(
        "street", "st", "road", "rd", "lane", "avenue", "ave", "marg", "gali", "galli", "nagar", "colony", "mohalla", "society", "sector", "sec", "apartment", "apartments", "ward", "tole", "chowk",
        "vihar", "enclave", "residency", "heights", "towers", "bazar", "bazaar", "bagh", "kunj", "basti", "extension", "extn", "estate", "vpo", "village", "vill", "tehsil", "teh", "distt", "district", "dist",
        "rue", "calle", "via", "avenida", "platz", "weg",
        "मार्ग", "गली", "नगर", "रोड", "सेक्टर", "कॉलोनी", "मोहल्ला", "वार्ड", "वडा", "टोल", "चोक", "चौक", "गाँव", "गांव", "गाउँ", "तहसील", "जिला", "ज़िला", "जिल्ला",
    )
    private val streetEndings = listOf("straße", "strasse", "gasse")
    private val besides = setOf("near", "opp", "opposite", "behind", "floor", "block", "phase", "plot", "tower", "main", "market", "po", "pin", "pincode", "के", "पास")
    private val houses = setOf("house", "h", "hno", "flat", "plot", "shop", "sco", "scf", "door", "room", "villa", "मकान", "फ्लैट", "घर")
    private val endings = listOf("nagar", "pur", "pura", "puram", "abad", "garh", "ganj", "नगर", "पुर", "गढ़")
    private val regions = setOf(
        "india", "nepal", "punjab", "haryana", "delhi", "himachal", "uttarakhand", "rajasthan", "gujarat", "maharashtra", "goa", "karnataka", "kerala", "telangana", "andhra", "odisha", "bihar", "jharkhand",
        "assam", "bengal", "kashmir", "jammu", "sikkim", "bagmati", "gandaki", "lumbini", "koshi", "madhesh", "karnali", "mumbai", "pune", "kolkata", "chennai", "bengaluru", "bangalore", "noida", "gurugram",
        "gurgaon", "lucknow", "indore", "bhopal", "patna", "ludhiana", "amritsar", "patiala", "mohali", "panchkula", "zirakpur", "shimla", "dehradun", "kathmandu", "pokhara", "butwal", "dharan",
        "भारत", "नेपाल", "पंजाब", "हरियाणा", "दिल्ली", "मुंबई", "काठमाडौं", "पोखरा",
    )

    /** Somebody says something: it may be about a place, and is no address. */
    private val sentence = setOf(
        "i", "you", "we", "me", "is", "are", "was", "were", "will", "please", "call", "meet", "meeting", "take", "then", "see", "send", "let", "thanks", "thank", "order", "starts", "going", "come", "reach",
        "moved", "today", "tomorrow", "tickets", "hai", "hain", "cha", "chha", "है", "हैं", "छ",
    )
}
