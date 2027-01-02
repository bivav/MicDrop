# Without a tap

Two switches for whoever wants their hands free. Both are off to begin with, and under [Advanced](settings.md#advanced).

## Listening by itself

The keyboard listens as soon as it opens in a text box. After every pause of a second, what was said until then is written and typed,
and it goes on listening. So it isn't typed while it is said.

- It listens again when the next box is chosen, and when the app has emptied the box: the message was sent.
- The microphone is on from then on, and the phone shows its dot for it. Until somebody talks, nothing is kept and nothing goes to
  OpenAI: only the last second and a half is remembered, so that the first word isn't lost. The phone itself
  [tells a voice from other sounds](#what-the-phone-hears).
- While it waits for a voice, Mochi is awake in the mic, and the bar is as always. When somebody talks, the mic grows as in every
  [dictation](dictation.md#start-and-finish), with the wave and ✕. While it only writes, three dots move in it.
- Sentences are typed in the order they were said, and only into the box they were said in. If that one is gone, they are in History.
  So they are on Android when the app started its box afresh meanwhile: on a web page, nothing tells it from the next one.
- Typing ends it: whoever types doesn't talk. What was said until then is still typed. Return and Delete don't end it.
- A tap on the mic drops it, and Mochi falls onto the keys as after every dictation. What was said until then is still typed. It stays
  off then, in every box and every app, also when the keyboard opens again or the phone had ended it, and it waits for no whistle
  either. The next tap calls it back: it listens again in that box, and by itself in every box after it. The switch in the app starts
  it anew, too, and says meanwhile that it is dropped.
- Where it can't listen by itself, as in a box for a password, the mic is for one dictation as always, and it stays dropped. Holding
  the mic is Raw, as always.
- ✕ drops what is being said and what is still being written, and the mic in the same way.
- "Mic drop, …" is an [order](orders.md) here as well, and carried out in its turn.
- After 30 seconds without a voice the microphone goes off, and when the keyboard closes.
- Never in a box for a password, a code or a card number. Android doesn't say what a number is for, so there it is never in a box for
  numbers, and not where the app asks keyboards to remember nothing, as in a private tab.
- While something else plays, only after a tap: on the iPhone the microphone could stop it, and on both it would be heard as well. On
  Android the same goes while another app records, and it never listens while the phone rings or somebody is on it. When another app
  begins to record there, a voice message say, the keyboard lets go of the microphone: with two that record, only one hears something.
  The iPhone takes the microphone away by itself.
- Whether the microphone should be on is looked at twice a second, and after every change. Every step of opening and closing it has a
  time limit. So changing boxes quickly can't leave it on, or keep it off. When it hears nothing at all for three seconds, it is opened
  again, and after the third time it says that there is no microphone.
- When a sentence can't be written, it says why and stops listening. The sentence is in History.
- A noise in which nothing was said types nothing and says nothing. The style, the language and the names count as always. The row to
  change the style only comes when it has stopped listening: it would take the place of all else.

## A whistle presses Return

- What Return does is up to the app: it sends the message, searches, or starts a new line. A keyboard can't press an app's own button.
- The whistle is there to send. Where Return only starts a new line, the line goes again after a moment, and the bar says that Return
  doesn't send there. WhatsApp's help names a switch for it, "Enter is send", in its settings under Chats.
- What was said before the whistle is typed first, without waiting for the pause. If it couldn't be written, or another box was chosen
  meanwhile, nothing is pressed: what is sent can't be taken back.
- It works without listening by itself. Then the microphone only waits for the whistle, and the mic is filled. Nothing that is said
  then is kept or sent. It goes off when no key was touched for a minute, and is back with the next one.
- It works in the same boxes as listening by itself.

## What the phone hears

Ten times a second the phone decides what the sound is. No sound leaves it for that.

- **A voice.** The iPhone asks Apple's own sound recognition. Android has none to ask, so MicDrop looks by itself: a voice has a pitch,
  as low as a man's or as high as a child's, and doesn't stay on one note as an engine, a fan or a beep does. Whispering has no pitch,
  so Android doesn't hear it.
- **A pause.** How loud it is, compared with the room in the last seconds and with whoever talks. Somebody far behind them doesn't keep
  a sentence open.
- **A whistle.** The phone has to be sure. A whistle that it misses is whistled again, but a wrong one sends something. A tune is one
  whistle. The iPhone asks Apple's sound recognition. Android looks for one pure tone with hardly anything beside it, that is held for
  a third of a second, wavers a little as breath does, and doesn't fade away like a bell. Somebody who whistles as steadily as a
  machine is missed now and then.
- **Ringtones.** A few sound like a whistle all the same: 6 of 150 to the iPhone, and 5 of 219 to Android. What the phone itself plays
  doesn't count on Android: while it makes a sound, and for two seconds after that, no whistle does. The iPhone has no such check.
- Singing and a television are voices as well, and on Android so are some melodies: a quarter of those ringtones. Then a sentence may
  be written that nobody meant to say.
