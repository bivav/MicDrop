# prompt-eval

Runs the samples in `samples.json` through the app's real prompts (read from `shared/data/prompts`, the same words the apps send) on OpenAI chat completions (default `gpt-6-luna`, reasoning_effort none, verbosity low, max_completion_tokens 400, store false).

What's covered (62 samples):
- **Dictation cleanup** (12): rambling, self-corrections, questions/instructions not answered, mixed Nepali/English kept romanized, spoken punctuation, silence.
- **Spoken language** (19, ids `spoken-*`): English, Nepali, Hindi, and both in one sentence, each word in the language it was said in.
- **Emoji** (5, ids `emoji-*`): Balanced adds one to a funny or thankful message, and none to a sad, neutral or work one.
- **English words in Nepali letters** (5, ids `letters-*`): which words Raw gets in English spelling, and that no Nepali or Hindi one is listed.
- **No em dash** (1, id `dash-1`).
- **Language command** (6, ids `lang-*`): what's sent after the app removed "… in Nepali" / "… in Hindi" (Devanagari, English words kept in English, English speech translated, `ta` register kept) and the default from Devanagari input (romanized).
- **Fix typos** (14, ids `fix-*`): typos, words that don't exist, Nepali that looks like English, names, grammar, lowercase style kept, slang/emoji kept, romanized Nepali untouched, already-correct text unchanged, questions not answered.

1. In your own terminal: `export OPENAI_API_KEY=...` (never paste the key into chat).
2. Run everything: `bash tools/prompt-eval/run.sh`
3. Flags:
   - `--level balanced|polished` cleanup level (default `balanced`).
   - `--only cleanup|proofread|letters|lang` runs just that group.
   - `--script romanized|nepali|hindi` script for cleanup samples that don't set their own (default `romanized`).
   - `--repeat N` asks N times: answers differ from one time to the next.
   - `--prompt FILE` tries a cleanup prompt variant (with `--only proofread`, one for Fix); `--model NAME`; `--reasoning EFFORT`.
   - `--print-prompt` shows the extracted prompt (with `--level`/`--script`, or `--only proofread`) and exits.
4. Results print and are saved to `results-<timestamp>.md` (gitignored, no key inside). Each sample shows its expectation next to the output; read them side by side.

The trailing-command parsing itself ("in Nepali", "Hindi mein", "नेपालीमा"…) is deterministic code, covered by the unit tests in `Core` (`LanguageCommandTests`), not by this harness.

Compare models: `./run.sh --model gpt-4o-mini` vs the default. Non-reasoning models (not `gpt-6*`/`gpt-5*`) get temperature 0.2 instead of reasoning_effort/verbosity/max_completion_tokens.

## With a real voice

The samples above begin with words, so they don't show what the speech model hears wrong. `voice.py` begins with the sound:

1. Read `voice/story.txt`, `chat.txt`, `english.txt`, `nepali.txt` and `mixed.txt` aloud, as you would dictate them, and save each recording beside its
   text with the same name: `voice/story.m4a`. QuickTime Player does it (File, New Audio Recording). Recordings are never committed.
2. In your own terminal, with the key set as above: `python3 tools/prompt-eval/voice.py`

It compares the prompts as they are now with those of the last commit (`--against REF` for another one), and with two other ways to ask the speech
model: without Hindi, and heard in each language's own letters. It says how many words are right, and `results-voice-<timestamp>.md` has which ones
aren't. Spelling that people do either way (cha or chha, aaja or aja) counts as right. All of it costs a few cents.
