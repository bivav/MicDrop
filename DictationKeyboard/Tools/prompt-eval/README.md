# prompt-eval

Runs the 12 dictation samples in `samples.json` through the real cleanup prompt (extracted from `CleanupPrompt.swift` at runtime) on OpenAI chat completions (gpt-4o-mini, temp 0.2, store false).

1. In your own terminal: `export OPENAI_API_KEY=...` (never paste the key into chat).
2. Run: `bash DictationKeyboard/Tools/prompt-eval/run.sh`
3. Flags: `--prompt FILE` tries a prompt variant; `--model NAME` overrides the model; `--print-prompt` shows the extracted prompt and exits.
4. Results print and are saved to `results-<timestamp>.md` (gitignored, no key inside).
5. Pass bar (Task 8): every sample keeps its meaning; none is answered or acted on; none turns formal or gains a greeting/sign-off; silence inserts nothing; about 3 s or less stop-to-text for a 15 s clip on Wi-Fi.
