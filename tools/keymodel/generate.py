#!/usr/bin/env python3
"""Builds shared/data/letter-pairs.json: letter-pair counts the keyboard uses to guess which key an in-between tap meant.

English prose comes from this Mac's man pages (rendered with mandoc). Romanized Nepali/Hindi chat words are
added with a weight so their letter patterns (aa, ch, kh, bh...) aren't treated as unlikely.
Only the 27x26 table of counts is written; no text is kept.

Usage: tools/keymodel/generate.py > shared/data/letter-pairs.json && shared/generate
"""
import glob, json, re, subprocess, sys

ROMANIZED = """
ma timi tapai ta hami uni u yo tyo k ke kina kasari kaha kahile kati kun cha chha chhu chau chan thiyo thiye
hunchha huncha hunna bhayo bhaye bhanne bhanyo bhannu garnu gara garne garchu garchhu gareko garyo garnus
jaane jaanchu jau jaun aau aaunu aayo aaja hijo bholi abhi ahile pachi pahile sanga lai le ko ki ka ra pani
ramro naramro thik sahi dherai alikati ali sabai kehi kei kunai mero timro tapaiko hamro uniko yaha tyaha
khana khanu khayo pani piuna basnu sutnu uthnu dinu linu dekhnu sunnu bujhnu bujhena bujhyau bhet bhetaula
dhanyabad dhanyavaad namaste maaf sorry hajur ho hoina haina hola holaa ni na ta re hai la ani tara kinabhane
mai main tum aap hum woh yeh kya kyun kaise kahan kab kitna hai hain tha thi the hoga hogi raha rahi rahe
karna karo kar kiya kiye karunga karungi jana jao gaya gayi aana aao aaya aayi kal parso accha acha theek
bahut thoda sab kuch koi mera tera aapka hamara unka yahan wahan khaana khaya pyaar dost bhai didi bahini
dai baba aama mummy papa ghar kaam paisa samay time bela din raat bihana beluka saanjh khushi dukha
""".split()

def man_text():
    pages = sorted(glob.glob("/usr/share/man/man1/*.1")) + sorted(glob.glob("/usr/share/man/man3/*.3"))[:400]
    for p in pages:
        try:
            out = subprocess.run(["mandoc", "-T", "ascii", p], capture_output=True, timeout=10).stdout
        except Exception:
            continue
        yield re.sub(rb".\x08", b"", out).decode("ascii", "ignore")

counts = [[0] * 26 for _ in range(27)]  # row 0: word start; rows 1-26: previous letter a-z

def add(word, weight=1):
    prev = 0
    for ch in word:
        i = ord(ch) - 97
        counts[prev][i] += weight
        prev = i + 1

words = 0
for text in man_text():
    for w in re.findall(r"[a-z]+", text.lower()):
        if 1 <= len(w) <= 20:
            add(w); words += 1
roman_weight = max(1, words // (len(ROMANIZED) * 40))  # romanized words ≈ 2.5% of the total
for w in ROMANIZED:
    add(w, roman_weight)

about = (f"{words} English words from man pages + {len(ROMANIZED)} romanized Nepali/Hindi words x{roman_weight}. "
         "Made by tools/keymodel/generate.py. Row 0 is the start of a word, then the letter before, a to z.")
rows = ",\n".join("    " + json.dumps(row) for row in counts)
print(f'{{\n  "about": {json.dumps(about)},\n  "counts": [\n{rows}\n  ]\n}}')
