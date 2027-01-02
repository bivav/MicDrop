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
- On the iPhone, iOS can pause what measures the voice, or leave it running while it hears nothing at all. It goes on, or a new
  one takes its place after a second, so the wave comes back. The recording isn't touched by that.
- A double tap on the mic doesn't finish: a tap less than `doubleTapMic` after the one that started it is ignored. A
  held one counts from when the finger came down.
- The keys work meanwhile. Emoji search and the clipboard wait until it is done. A delete key that is still held when the message
  comes stops, so it takes nothing of it.
- While writing, three dots move in the mic. Then the text goes into the box, with a space before it if it follows a word.
- Less than `shortestRecording`, or nothing said, types nothing. The first costs nothing either.
- The Mac's Mochi sits in the mic's place meanwhile. A tap drops it in from above, asleep, with two small bounces and
  without a sound: the recording would have it. It opens its eyes when the microphone really listens. From then on its mouth is the
  wave, and the lights in its handle climb with the voice. ✕ makes it small until it is gone, and the mic is back. Until it can be
  drawn, and where it can't be, the mic stays and is pink. With Reduce Motion, or animations off, it is there while it listens, and
  keeps still.
- When it is done listening, the Mac's Mochi drops out of the mic onto the lowest row of keys, with two or three bounces. The keys
  give way, and a ring of pink light runs out over them. The phone taps softly (on the iPhone with Full Access) and makes the Mac's
  soft thud, with the second knock where it bounces. The thud is quiet in silent mode and never stops music. The keys work
  meanwhile, and the drop never holds up the text. Once the keyboard is closed, nothing falls and nothing is heard. With Reduce
  Motion, or animations off, nothing falls either.

## Opens on the mic

So that talking is the first thing to do, the keyboard can come up with Mochi in place of the keys. Settings chooses
[what it opens on](settings.md#keyboard-opens-on): the mic, to begin with, or the keys.

- Every time the keyboard comes up, Mochi drops in from above, asleep, with two small bounces, and sits in the middle of the
  key area, on a floor with its soft shadow and the spotlight, with "Tap to talk" small below. It breathes, and now and then
  it peeks at the box and dozes off again. The strip stays above it, as always. Its mic is ⌨ meanwhile, which brings the keys.
- A tap anywhere there starts a dictation and a hold a [Raw](#raw) one, as on the mic in the strip.
- While it listens there is no wave: Mochi is it. It opens its eyes, its mouth is the wave, the lights in its handle climb
  with the voice, and it glows. The spotlight grows a little with the voice. ✕ and the style are in the strip as always.
- A tap finishes. Mochi hops off and drops onto the floor with the thud. Where it lands, its glow swells softly with each
  bounce, and a ring of baby pink light runs out over the places of the keys, as over the keys themselves. Then it lies
  there, eyes happily closed, and fades. Three dots in front of "Writing…" meanwhile.
- The keys come once the message is in the box. They form: the ring runs out from where Mochi landed, and each key comes in
  as it reaches it, rising into place. That ring is the keys' own colour, not pink: pink is for the mic. Cancelled, with
  nothing heard or when it fails, Mochi drops in again: nothing was typed.
- ⌨ brings the keys the same way, from where Mochi sits, and Mochi goes back into the strip, also while it listens, which
  then goes on in the strip. There it is small, in place of the mic: a tap brings it back to the key area, where it listens,
  a hold for Raw. While it listens in the strip, a tap finishes, and it drops onto the keys as the mic does.
- With the keys chosen in Settings, the strip has its mic, and everything is as always.
- With animations off, Mochi sits still, nothing falls, and the keys come at once. Where Mochi can't be drawn, there is the
  mic in its place, pink while it listens.
- It opens on the keys where the mic can't help: a password, a number, an email or a web address, before there is a
  key, and without the microphone.
- [Without keys](typing.md#without-keys) the keyboard is only its bar, with no key area to sit in: it opens on that, and
  Mochi comes into the mic as it does there.

## Raw

Holding the mic for `holdForRaw` types what was said as it was heard, without the cleanup. The pill shows "Raw".

It looks like a chat message, with ".." where there is a gap, and no commas or full stops:

- A full stop between two sentences is "..". A comma is ".." only between two longer parts, of at least four words each. Any other
  comma is left out: "Ah, bharkhar khako" is "Ah bharkhar khako".
- The end has ".." when the message has one before it, and nothing otherwise. So a short message is only its words.
- Question and exclamation marks stay. So do the signs inside numbers, links and short forms (10,000, 3.5, a.m., Dr.).
- When the speech model wrote Nepali letters, English words too ("किबोर्ड"), the rules put them in English letters. No rule knows how
  every English word is spelled, so OpenAI is asked once which of the other words are English, and how those are spelled
  (`shared/data/prompts/letters.txt`). It never writes the message: a word is only taken when it sounds like the one that was heard: it
  begins with the same sound, and at most one consonant in three differs. Everyday Nepali and Hindi words (`neverEnglish` in
  `shared/data/devanagari.json`) are never replaced, whatever they sound like: दुई is never "two". Every other word stays what it was, and
  "mamu darshan" never becomes "Namaskar". Without an answer the rules spell everything. When the
  rules know all the words, nothing is asked.
- A Nepali ending on an English word stands apart: "keyboard lai".
- The rest is done by rules, the same everywhere, without asking OpenAI: also for a Raw that OpenAI translated, and for Raw in the row
  afterwards. History keeps what was heard with all its signs, and Balanced and Polish have commas and full stops as always.
- While it is typed live, the last sign waits until more is said.
- Nepali is written as it is spoken, not as in books, which is how the speech model often hears it: "pariraheko" is "parirako", and
  "sabai" is "sab". The words and endings are `spokenWords` and `spokenEndings` in `shared/data/devanagari.json`, to add more to.
  Only whole words in English letters change, and nothing in links.
- A laugh gets a 😂 right after it, in place of ".." or a comma: "Hahaha, kata ho?" is "Hahaha 😂 kata ho?" It is "haha", "hehe" or "hihi",
  however long, or "ha" or "heh" at least twice in a row, but not when it is asked ("Ha? Ha?") and not "haa haa", which is yes. "[laughter]", as a speech model can write
  it, becomes "haha". Laughing on gets one, and a laugh that has an emoji already gets
  none. What counts is `laughs`, `laughsApart` and `laughNotes` in `shared/data/devanagari.json`. Nothing else gets an emoji in Raw. While it is typed
  live, the 😂 waits until more is said, or for the end.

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
- It is recorded as always. When the line breaks, or iOS paused the sound for a moment, the recording is used and takes the place
  of what was typed. When something else was typed meanwhile, the text is left alone and the whole dictation is in History.
- ✕ takes back what was typed.

## Levels

Raw, Balanced and Polish, the same three as in the row [after a dictation](restyle.md#balanced-and-polish). The ✦ pill goes to the next
one, also while recording, but one that is said can't become Raw any more. A message in the strip changes nothing about that. The prompts are in `shared/data/prompts/`.

Balanced is on to begin with, and keeps everything that was said. Polish writes what was meant, in fewer words. A custom prompt takes
the place of Polish. Who had Raw on keeps it, and who had Light or Shorten on has Balanced. The three are also on the app's first page,
with an example of what each one makes of the same words.

Balanced ends a message that is clearly casual and friendly with a fitting emoji, two at most: 😂 for something funny, 🙏 for thanks. A
serious, sad, angry, neutral or work message gets none. The rule is `shared/data/prompts/emojis.txt`, and holds as well when Balanced
is chosen in the row after a dictation. Polish adds none, and Raw only [for a laugh](#raw). Both keep those that are there.

No level writes an em dash (—): a comma, a full stop or a new sentence does it. Balanced and Polish in the row add none either.

Some rules hold with a custom prompt too: no em dash is written, a question or an instruction that was said is never answered or
carried out, and only the message comes back. Nothing is translated and Nepali and Hindi stay in English letters, unless the custom prompt
asks for something else.

## Language

"in Nepali" or "in Hindi" at the very end asks for that script, and is not typed. Otherwise both stay in English letters.
Raw does this [without changing a word](#raw), and Balanced and Polish in the row afterwards keep to the script as well.
Nothing is translated unless only English was spoken. The exact rules are in `shared/examples/language.json`.

### Spoken language

The [setting](settings.md#always-write-in) to begin with. People speak only English, only Nepali, or both in one sentence, and it is
written just like that: "Sky ekdam halka blue thiyo, looking around like, aaja ke adventure hola?"

- Every word stays in the language it was said in. No word is translated, also not to make the grammar of a mixed sentence right.
- Nepali stays Nepali and never turns into Hindi, which has the same letters and many words that sound alike.
- A word said twice on purpose stays twice, with a hyphen ("ali-ali"). "Like" is left out only where it means nothing.
- How close two people are stays as it was said: "ta, tero, chas" for close friends, "timi, timro, chau" a little more respectful,
  "tapai, hajur, hunuhuncha" for respect. None becomes another, the verb neither, and who mixes them keeps the mix.
- The small words of Nepali talk stay, because they mean something: "ni", "ra", "na", "ta", "la", "hai", and "ah" for yes. So do
  slang and swear words.
- Nepali is written as it is spoken, with its short forms: "garirako", not "gariraheko". No level makes it bookish.
- A Nepali word that was heard as an English or Hindi one ("Annie" for "ani") is put right where only the Nepali one makes sense.
- The speech model is told which languages to expect: those in `shared/data/prompts/spoken-languages.txt`. When OpenAI refuses them,
  the recording is sent again without them. With a language chosen to always write in, anything can be spoken, so none are sent.
- `tools/prompt-eval/voice.py` tries this with recordings of a real voice.

## Always in one language

A [choice in Settings](settings.md#always-write-in), and behind the three dots of the keyboard too: English, Hinglish,
Hindi, Nepali, Romanized Nepali, Punjabi, Kannada or Japanese. To begin with it is the language that is spoken. Otherwise what is said in any language is written in the chosen one. On the Mac it is a switch, for English.

- It translates what is meant, in the same tone. Hinglish is Hindi in English letters, and Romanized Nepali is Nepali in them, as people text
  ("Timi k gardai?"). Hindi and Nepali are in Devanagari, Punjabi in
  Gurmukhi, and Kannada and Japanese in their own letters.
- In English no word of the other language is left, except names and words that English has no word for (chai, puja). In Hindi, Nepali,
  Punjabi and Kannada, the English words people use when they text (meeting, call) stay as they are, in English letters. The rules are in
  `shared/data/prompts/always.txt`, and those of each language in `always-….txt` beside it.
- On a phone it is for everything that is dictated: Raw, Balanced and Polish, also in the row afterwards, and holding the mic. It
  comes before a custom prompt. Raw is then every word, only in the other language, so it asks OpenAI too. On the Mac holding the key
  still translates nothing.
- Raw isn't typed while it is said then: a sentence can be translated only once it is there.
- "in Nepali" or "in Hindi" at the very end still asks for that, for this one dictation, and "in English" for English.
- No space goes before or after Japanese and Chinese letters.
- Text that was typed by hand stays in its language when the star rewrites it, and Fix never translates.
- When OpenAI can't be asked, the words go in as they were said, and a message says so. History keeps them below what was written.

## Names spelled right

The user's own [words](dictionary.md#your-words), names above all, go to OpenAI with everything that is dictated, in every style and language.

- The speech model gets it with the sound, so it listens for them. That also helps Raw, which nothing corrects afterwards.
- The clean-up gets it too, also with a custom prompt, and so do Balanced and Polish in the row for what was said. What sounds like
  one of them becomes that name. One that wasn't said is never added.
- They are hints: a name can still come out wrong now and then.
- When OpenAI refuses a request with names, the recording is sent once more without them.
- What is typed by hand never goes with them, and Fix leaves names alone.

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
- When only the cleanup fails, the words are typed as Raw types them.
- Without a key, or without the microphone, the mic is dimmed and the strip says what to do.
