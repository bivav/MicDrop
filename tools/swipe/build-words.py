#!/usr/bin/env python3
"""Builds the swipe word list (format: SwipeWords.swift) from Android's open-source English list plus extra-words.txt.

The source is en_US_wordlist.combined.gz (Apache 2.0) from android.googlesource.com,
platform/packages/inputmethods/LatinIME, dictionaries/. Swear words, and the slurs in left-out-words.txt, are left out: a swipe never guesses them.

Usage: python3 -I build-words.py en_US_wordlist.combined.gz swipe-words.bin [--count 50000]
"""
import argparse, gzip, pathlib, re, struct

ap = argparse.ArgumentParser()
ap.add_argument("source"); ap.add_argument("out"); ap.add_argument("--count", type=int, default=50000)
ap.add_argument("--chat", type=float, default=160)
args = ap.parse_args()

raw = pathlib.Path(args.source).read_bytes()
text = (gzip.decompress(raw) if raw[:2] == b"\x1f\x8b" else raw).decode("utf-8")
extra = {}
for line in pathlib.Path(__file__).with_name("extra-words.txt").read_text().splitlines():
    if line and not line.startswith("#"):
        word, common = line.split()
        extra[word.lower()] = (int(common), word)

best = {}  # lowercase -> (commonness, as written)
swears = {w for w in pathlib.Path(__file__).with_name("left-out-words.txt").read_text().split("\n") if w and w[0] != "#"}
for line in text.splitlines():
    if not line.startswith(" word="):
        continue
    fields = dict(p.split("=", 1) for p in line.strip().split(",") if "=" in p)
    word, common = fields["word"], int(fields["f"])
    if "possibly_offensive" in fields:
        swears.add(word.lower())
    if common == 0 or word.lower() in swears or "not_a_word" in fields:
        continue
    if not re.fullmatch(r"[A-Za-z]+(?:'[A-Za-z]+)*'?", word):
        continue
    if common > best.get(word.lower(), (0, ""))[0]:
        best[word.lower()] = (common, word)
# "dog's" costs a place and gives "dogs" a rival on the same path; the common ones (it's, that's) stay.
for key in [k for k in best if k.endswith("'s") and k[:-2] in best and best[k][0] < 110]:
    del best[key]
best.update({k: max(v, best.get(k, (0, ""))) if best.get(k, (0, ""))[1] == v[1] else v for k, v in extra.items()})

# The list is from formal text: there "poetry" beats "pretty", and "bored" is rare. The app's own list of everyday
# chat words, most common first, sets how common those are at least.
chat = (pathlib.Path(__file__).parents[2] / "Core/Sources/DictationCore/Typing/CommonWords.swift").read_text()
for rank, word in enumerate(dict.fromkeys(chat.split('"""')[1].replace("\\\n", " ").split())):
    if word.lower() in swears:
        continue
    common, written = best.get(word.lower(), (0, word))
    best[word.lower()] = (max(common, round(args.chat - 0.05 * rank)), written)

def path(word):
    return re.sub(r"(.)\1+", r"\1", re.sub("[^a-z]", "", word.lower()))

words = [(c, w) for c, w in best.values() if len(path(w)) > 1]
words.sort(key=lambda e: (-e[0], e[1]))
words = words[: args.count]
groups = [[] for _ in range(26 * 26)]
for common, word in words:
    p = path(word)
    groups[(ord(p[0]) - 97) * 26 + ord(p[-1]) - 97].append((common, word))

starts, text_starts, commons, texts, n = [], [0], bytearray(), bytearray(), 0
for group in groups:
    starts.append(n)
    for common, word in group:
        texts += word.encode(); text_starts.append(len(texts)); commons.append(min(255, common)); n += 1
starts.append(n)
out = b"SWL1" + struct.pack("<I", n) + struct.pack(f"<{len(starts)}I", *starts)
out += struct.pack(f"<{len(text_starts)}I", *text_starts) + bytes(commons) + bytes(texts)
pathlib.Path(args.out).write_bytes(out)
print(f"{n} words, {len(out):,} bytes, least common {words[-1]}")
