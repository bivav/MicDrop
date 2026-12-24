package com.bivav.micdrop.core

public object ApiKeyFormat {
    /**
     * Without white space around it. Null unless it starts with "sk-" and has at least 20 characters,
     * all of which can be sent in a header: a stray invisible one would only fail later.
     */
    public fun normalized(input: String): String? =
        input.trimmed().takeIf { it.startsWith("sk-") && it.length >= 20 && it.all { c -> c in '!'..'~' } }

    /** "sk-…" and the last four characters. */
    public fun masked(key: String): String = "sk-…" + key.takeLast(4)
}
