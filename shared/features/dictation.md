# Dictation

Speak, and a clean message appears in the box you were typing in.

## Start and finish

- Tapping the mic opens the voice screen in place of the keys. It counts **2 · 1** (`countBeat` each) and records from the
  first number on, so nothing said early is lost. If the microphone isn't ready by then, the 1 stays until it is.
- While listening, the wave follows the voice and the time shows below it. ✓, the mic or the wave finishes.
- While writing, the wave calms down and stars run along it. Then the text goes into the box, with a space before it if it
  follows a word, and the voice screen stays open for another one.
- Less than `shortestRecording`, or nothing said, types nothing. The first costs nothing either.

## Raw

Holding the mic for `holdForRaw` types what was said as it was heard, without the cleanup. The level pill shows "Raw".

## Levels

Light, Balanced and Polished decide how much is tidied up. The ✦ pill goes to the next one, also while recording. A custom
prompt in Settings replaces them. The prompts are in `shared/data/prompts/`.

## Language

"in Nepali" or "in Hindi" at the very end asks for that script, and is not typed. Otherwise both stay in English letters.
Nothing is translated unless only English was spoken. The exact rules are in `shared/examples/language.json`.

## Cancel

✕ stops at once, at any point. Nothing is typed, and nothing is kept in History.

## Never in the wrong place

A dictation only goes into the box it started in. When the user has moved to another box, or closed the keyboard, it goes
to History instead. When the keyboard closes while recording, what was said until then is kept and finished later.

## Interruptions

- It stops by itself at the longest length set in Settings, and types what was said.
- When the phone takes the microphone away (a call, say), what was said is typed, with a message that it stopped early.
- When the app is killed while recording, the recording is finished the next time the keyboard or the app opens, and goes
  to History.

## Errors

- No connection, no credit and so on show a short message (`message` in `strings.json`). The recording is kept in History,
  to try again.
- When only the cleanup fails, the words are typed as they were heard.
- Without a key, or without the microphone, the mic is dimmed and the strip says what to do.
