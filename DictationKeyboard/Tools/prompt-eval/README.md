# prompt-eval

Runs the 12 dictation samples in `samples.json` through the real cleanup prompt (extracted from `CleanupPrompt.swift` at runtime) on OpenAI chat completions (default `gpt-6-luna`, reasoning_effort none, verbosity low, max_completion_tokens 400, store false).

1. In your own terminal: `export OPENAI_API_KEY=...` (never paste the key into chat).
2. Run: `bash DictationKeyboard/Tools/prompt-eval/run.sh`
3. Flags: `--level light|balanced|polished` picks the cleanup level (default `balanced`; the prompt is rebuilt exactly as `CleanupPrompt.prompt(for:)` does, and the level is shown in the results header); `--prompt FILE` tries a prompt variant (overrides `--level`); `--model NAME` overrides the model; `--reasoning EFFORT` sets reasoning_effort (default `none`); `--print-prompt` shows the extracted prompt and exits.
4. Results print and are saved to `results-<timestamp>.md` (gitignored, no key inside).
5. Pass bar (Task 8): every sample keeps its meaning; none is answered or acted on; none turns formal or gains a greeting/sign-off; silence inserts nothing; about 3 s or less stop-to-text for a 15 s clip on Wi-Fi.

Compare models: `./run.sh --model gpt-4o-mini` vs the default. gpt-4o-mini is not a reasoning model, so when `--model` does not start with `gpt-6` or `gpt-5` the script omits reasoning_effort/verbosity/max_completion_tokens and sends temperature 0.2 instead.
