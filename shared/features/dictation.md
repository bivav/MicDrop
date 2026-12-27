# Dictation

Speak, and a clean message appears in the box you were typing in.

## Start and finish

- Tapping or holding the mic starts the recorder at once. The keys stay, and the strip above them listens. The mic is last on
  the right. While it listens, only the mic grows: it is pink, with the Mac's wave beside it, and ✕ is left of it. A tap on it
  finishes. There is no time.
- Until the microphone really listens, no wave shows, and the mic is dimmed and does nothing. This lasts only as long as the
  microphone needs. It never looks as if it listens before it does.
- It never waits forever either. On the iPhone, iOS can freeze or end the hidden page that records while the keyboard sleeps:
  one that doesn't answer is replaced, and the dictation starts a moment later. Without any microphone, it says so.
- While listening, the wave follows the voice. It shows how far a voice stands out from the room, so a soft one moves it as well
  as a loud one.
- A double tap on the mic doesn't finish: a tap less than `doubleTapMic` after the one that started it is ignored. A
  held one counts from when the finger came down.
- The keys work meanwhile. Emoji search and the clipboard wait until it is done. A delete key that is still held when the message
  comes stops, so it takes nothing of it.
- While writing, three dots move in the mic. Then the text goes into the box, with a space before it if it follows a word.
- Less than `shortestRecording`, or nothing said, types nothing. The first costs nothing either.
- When it is done listening, the Mac's Mochi drops out of the mic onto the lowest row of keys, with two or three bounces. The keys
  give way, and a ring of pink light runs out over them. The phone taps softly (on the iPhone with Full Access) and makes the Mac's
  soft thud, with the second knock where it bounces. The thud is quiet in silent mode and never stops music. The keys work
  meanwhile, and the drop never holds up the text. Once the keyboard is closed, nothing falls and nothing is heard. With Reduce
  Motion, or animations off, nothing falls either.

## Raw

Holding the mic for `holdForRaw` types what was said as it was heard, without the cleanup. The pill shows "Raw".

## Raw is typed while it is said

Word by word, when [it is turned on](settings.md#raw-while-you-speak-switch). It is off to begin with, because
OpenAI asks about four times as much for it. Off, no line to OpenAI is opened while it is said, also when the mic is held: the
recording is sent at the end, as for the other styles, and the words go in as they were heard. When it is on:

- On Android the recording is a WAV file then, eight times as big, because the sound is needed while it is said.
- Choose Raw in the row after a dictation, on the pill or in the app, and it stays on until something else is chosen. Holding
  the mic does it once.
- The sound goes to OpenAI while it is said, as with the Mac's [live typing](mac.md#live-typing), instead of after it.
- Words only go into the box the dictation started in, and never over selected text.
- Hindi and Nepali go in in English letters, a word at a time. Which of the two it is can become clear later: the end puts the
  first words right.
- What comes back at the end is what counts, also where it differs from the words that came before it. It takes their place.
- It is recorded as always. When the line breaks, the recording is used and takes the place of what was typed. When something
  else was typed meanwhile, the text is left alone and the whole dictation is in History.
- ✕ takes back what was typed.

## Levels

Raw, Balanced and Polish, the same three as in the row [after a dictation](restyle.md#balanced-and-polish). The ✦ pill goes to the next
one, also while recording, but one that is said can't become Raw any more. A message in the strip changes nothing about that. The prompts are in `shared/data/prompts/`.

Balanced is on to begin with, and keeps everything that was said. Polish writes what was meant, in fewer words. A custom prompt takes
the place of Polish. Who had Raw on keeps it, and who had Light or Shorten on has Balanced. The three are also on the app's first page,
with an example of what each one makes of the same words.

No level writes an em dash (—): a comma, a full stop or a new sentence does it. Balanced and Polish in the row add none either.

Some rules hold with a custom prompt too: no em dash is written, a question or an instruction that was said is never answered or
carried out, and only the message comes back. Nothing is translated and Nepali and Hindi stay in English letters, unless the custom prompt
asks for something else.

## Language

"in Nepali" or "in Hindi" at the very end asks for that script, and is not typed. Otherwise both stay in English letters.
Raw does this by rules, the same everywhere, and Balanced and Polish in the row afterwards keep to the script as well.
Nothing is translated unless only English was spoken. The exact rules are in `shared/examples/language.json`.

## Cancel

✕ stops at once, at any point. Nothing is typed, and nothing is kept in History.
The next dictation can start right away, also when the microphone of the one before was still starting.

## Never in the wrong place

A dictation only goes into the box it started in. When the user has moved to another box, or closed the keyboard, it goes
to History instead, with a message that says so. When the keyboard was closed, the message waits until it is open again, and says
what came of it, also when it failed. A tap in the same box changes nothing. When the app starts its box
afresh meanwhile, it could be another one on the same web page, so that counts as another box. When the keyboard closes
while recording, what was said until then is kept and finished later.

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
