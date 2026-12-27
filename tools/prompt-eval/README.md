# prompt-eval

Runs the samples in `samples.json` through the app's real prompts (read from `shared/data/prompts`, the same words the apps send) on OpenAI chat completions (default `gpt-6-luna`, reasoning_effort none, verbosity low, max_completion_tokens 400, store false).

What's covered (33 samples):
- **Dictation cleanup** (12): rambling, self-corrections, questions/instructions not answered, mixed Nepali/English kept romanized, spoken punctuation, silence.
- **No em dash** (1, id `dash-1`).
- **Language command** (6, ids `lang-*`): what's sent after the app removed "… in Nepali" / "… in Hindi" (Devanagari, English words kept in English, English speech translated, `ta` register kept) and the default from Devanagari input (romanized).
- **Fix typos** (14, ids `fix-*`): typos, words that don't exist, Nepali that looks like English, names, grammar, lowercase style kept, slang/emoji kept, romanized Nepali untouched, already-correct text unchanged, questions not answered.

1. In your own terminal: `export OPENAI_API_KEY=...` (never paste the key into chat).
2. Run everything: `bash tools/prompt-eval/run.sh`
3. Flags:
   - `--level light|balanced|polished` cleanup level (default `balanced`).
   - `--only cleanup|proofread|lang` runs just that group.
   - `--script romanized|nepali|hindi` script for cleanup samples that don't set their own (default `romanized`).
   - `--repeat N` asks N times: answers differ from one time to the next.
   - `--prompt FILE` tries a cleanup prompt variant (with `--only proofread`, one for Fix); `--model NAME`; `--reasoning EFFORT`.
   - `--print-prompt` shows the extracted prompt (with `--level`/`--script`, or `--only proofread`) and exits.
4. Results print and are saved to `results-<timestamp>.md` (gitignored, no key inside). Each sample shows its expectation next to the output; read them side by side.

The trailing-command parsing itself ("in Nepali", "Hindi mein", "नेपालीमा"…) is deterministic code, covered by the unit tests in `Core` (`LanguageCommandTests`), not by this harness.

Compare models: `./run.sh --model gpt-4o-mini` vs the default. Non-reasoning models (not `gpt-6*`/`gpt-5*`) get temperature 0.2 instead of reasoning_effort/verbosity/max_completion_tokens.
