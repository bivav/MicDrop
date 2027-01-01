#!/usr/bin/env python3
"""Tries Spoken Language with recordings of a real voice: what OpenAI hears, and what the app then types.

    tools/prompt-eval/voice.py [--against REF] [--repeat N] [FOLDER]

FOLDER (voice/ beside this file to begin with) has a text and a recording of it with the same name: story.txt and story.m4a.
Each recording goes through the prompts as they are now, as they were in the commit REF (HEAD to begin with), and two other ways to ask
the speech model. The key is read from OPENAI_API_KEY only, and is never shown or written down.
"""
import argparse
import concurrent.futures
import datetime
import difflib
import json
import os
import pathlib
import re
import subprocess
import sys
import urllib.error
import urllib.request
import uuid

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PROMPTS = "shared/data/prompts"
SERVER = "https://api.openai.com/v1/"
SOUND = {".m4a": "audio/mp4", ".mp4": "audio/mp4", ".mp3": "audio/mpeg", ".wav": "audio/wav", ".ogg": "audio/ogg", ".webm": "audio/webm"}
OWN_LETTERS = "Casual chat speech. The speaker mixes English and Nepali, often in one sentence. Write every word in the language it was said in."


def words_of(name, ref=None):
    """A prompt as it is now, or as it was in a commit. None when there was none."""
    path = f"{PROMPTS}/{name}.txt"
    if ref is None:
        return (ROOT / path).read_text(encoding="utf-8").rstrip("\n")
    found = subprocess.run(["git", "-C", str(ROOT), "show", f"{ref}:{path}"], capture_output=True, text=True)
    return found.stdout.rstrip("\n") if found.returncode == 0 else None


def rules(ref=None):
    """As CleanupPrompt puts Balanced together."""
    parts = [words_of("cleanup", ref).replace("{language}", words_of("cleanup-language", ref)),
             words_of("script-romanized", ref), words_of("level-balanced", ref)]
    return "\n".join(parts) + "\nThe transcript is between <transcript> tags.\n"


def setups(ref):
    def languages(ref=None):
        return [code for code in (words_of("spoken-languages", ref) or "").split(", ") if code]
    now = {"hint": words_of("transcription"), "languages": languages(), "rules": rules()}
    return {
        "before": {"hint": words_of("transcription", ref), "languages": languages(ref), "rules": rules(ref)},
        "now": now,
        "now, without Hindi": {**now, "languages": [code for code in languages() if code != "hi"]},
        "now, heard in own letters": {**now, "hint": OWN_LETTERS},
    }


def plain(text):
    """Words without what people spell either way: capitals, signs, chha or cha, aa or a."""
    text = re.sub(r"['’]", "", text.lower())
    for one, other in (("chh", "ch"), ("aa", "a"), ("ee", "i"), ("oo", "u")):
        text = text.replace(one, other)
    return [{"ke": "k"}.get(word, word) for word in re.findall(r"\w+", text)]


def compare(wanted, got):
    """How many of the words are right (0 to 1), and the others as (wanted, got)."""
    a, b = plain(wanted), plain(got)
    wrong = [(" ".join(a[i:j]), " ".join(b[k:m])) for what, i, j, k, m in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes()
             if what != "equal" and "".join(a[i:j]) != "".join(b[k:m])]
    missed = sum(max(len(one.split()), len(other.split())) for one, other in wrong)
    return max(0.0, 1 - missed / max(1, len(a))), wrong


def form(fields, file):
    boundary = uuid.uuid4().hex
    body = b"".join(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode() for name, value in fields)
    body += (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="audio{file.suffix.lower()}"\r\n'
             f"Content-Type: {SOUND[file.suffix.lower()]}\r\n\r\n").encode() + file.read_bytes() + f"\r\n--{boundary}--\r\n".encode()
    return body, f"multipart/form-data; boundary={boundary}"


def ask(path, body, kind, key):
    request = urllib.request.Request(SERVER + path, data=body, headers={"Content-Type": kind, "Authorization": f"Bearer {key}"})
    try:
        with urllib.request.urlopen(request, timeout=90) as answer:
            return json.load(answer)
    except urllib.error.HTTPError as error:
        try:
            why = json.load(error)["error"]["message"]
        except (ValueError, KeyError, TypeError):
            why = ""
        raise RuntimeError(f"OpenAI said {error.code}: {why}".replace(key, "…")) from None


def dictate(file, setup, key):
    """(what was heard, what is typed)"""
    fields = [("model", "gpt-transcribe"), ("response_format", "json"), ("prompt", setup["hint"])]
    heard = ask("audio/transcriptions", *form(fields + [("languages[]", code) for code in setup["languages"]], file), key)["text"].strip()
    chat = {"model": "gpt-6-luna", "reasoning_effort": "none", "verbosity": "low", "store": False,
            "max_completion_tokens": max(400, 2 * len(heard)),
            "messages": [{"role": "system", "content": setup["rules"]}, {"role": "user", "content": f"<transcript>\n{heard}\n</transcript>"}]}
    typed = ask("chat/completions", json.dumps(chat).encode(), "application/json", key)["choices"][0]["message"]["content"]
    return heard, (typed or "").strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("folder", nargs="?", type=pathlib.Path, default=HERE / "voice")
    parser.add_argument("--against", default="HEAD", metavar="REF")
    parser.add_argument("--repeat", type=int, default=2, metavar="N")
    asked = parser.parse_args()
    pairs = [(text, sound) for text in sorted(asked.folder.glob("*.txt"))
             for sound in sorted(asked.folder.glob(text.stem + ".*")) if sound.suffix.lower() in SOUND]
    if not pairs:
        sys.exit(f"No recordings in {asked.folder}. Read a text aloud there and save it with the same name: story.txt is story.m4a.")
    key = os.environ.get("OPENAI_API_KEY", "")
    if not key:
        sys.exit("OPENAI_API_KEY is not set. Set it in your own terminal, and never paste it into a chat.")
    if words_of("cleanup", asked.against) is None:
        sys.exit(f"No commit {asked.against} with prompts.")

    jobs, ways = {}, setups(asked.against)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        for way, setup in ways.items():
            for text, sound in pairs:
                for turn in range(max(1, asked.repeat)):
                    jobs[way, text, turn] = pool.submit(dictate, sound, setup, key)
    lines, table = [], []
    for way in ways:
        scores = []
        lines.append(f"\n## {way}")
        for (which, text, _), job in jobs.items():
            if which != way:
                continue
            try:
                heard, typed = job.result()
            except (RuntimeError, OSError, KeyError, ValueError) as error:
                lines.append(f"\n### {text.stem}: failed\n\n{error}")
                continue
            score, wrong = compare(text.read_text(encoding="utf-8"), typed)
            scores.append(score)
            lines += [f"\n### {text.stem}: {score:.0%} of the words", f"\nHeard: {heard}", f"\nTyped: {typed}", ""]
            lines += [f"- {one or '(nothing)'} → {other or '(left out)'}" for one, other in wrong]
        failed = sum(1 for (which, _, _) in jobs if which == way) - len(scores)
        average = f"{sum(scores) / len(scores):6.1%}" if scores else "     –"
        table.append(f"{average}  {way}" + (f" ({failed} failed)" if failed else ""))
    report = HERE / f"results-voice-{datetime.datetime.now():%Y%m%d-%H%M%S}.md"
    report.write_text("# Spoken Language with a real voice\n\nWords that are right:\n\n" + "\n".join(f"    {line}" for line in table)
                      + "\n" + "\n".join(lines) + "\n", encoding="utf-8")
    print("Words that are right:", *table, f"All of it: {report}", sep="\n")


if __name__ == "__main__":
    main()
