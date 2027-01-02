# Only on a Mac

The Mac app isn't a keyboard. It types into whatever app is in front, and shows nothing the rest of the time.

## Shortcut

- One key starts and ends the talking: **End** (fn → on a MacBook), or another one picked in the card. Tap it, talk, tap it
  again. Esc drops it.
- The key can be F1 to F20, Home, Page Up and the like, any key with ⌥ or ⌃, or the right-hand ⌥, ⌘ or ⌃ alone. Keys
  needed for writing, and ⌘ with a letter, are refused.
- ⌥, ⌘ or ⌃ alone with a click or another key, sooner than a tap takes, was meant for the app in front. Held longer it is for
  talking, and then clicks and keys go to the app and what was said is kept. Esc drops it.
- When the microphone goes away while it listens (AirPods that die, say), the talking ends there. What was said is typed, with
  a note to check the end.
- It does nothing in a password box: macOS keeps the keys from every app there. The card says so.
- Since macOS 27.3 MicDrop can be allowed for some apps only. Then macOS shows it no keys, so it reserves the shortcut, and
  Esc and Return while it listens. It sees no other key. ⌥, ⌘ or ⌃ alone can't be reserved: that needs access to all apps, and the
  card says so.
- While it listens, a click on the mic in the menu bar ends the talking too. That also works when a password box has the
  cursor by then.

## Return ends the talking

- While **Listen in every text box** is off, Return and Enter end the talking, after a tap and while the shortcut is held. With it
  on, Return is only for the app in front, and MicDrop goes on listening.
- MicDrop stops listening at once. When something of what was said isn't in the box yet, Return waits for that: a message is never sent
  without its last words. Then MicDrop presses it, once.
- What was typed along is there already, so only the last words are added. With **Fix it when I pause** on, what came after the last pause is put
  right from the words that were heard, which is quicker than from the recording. Above 1,800 letters the recording is used.
- When the words couldn't be written, Return isn't pressed, and the note next to the pointer says where they are. When nothing
  was said, it is pressed.
- It isn't pressed either when another box or app has the cursor by then, or when somebody typed meanwhile. A second Return isn't
  held back.
- In another app than the one the talking started in, Return is for that app, at once.
- With **Whistle to press Enter** on, a [whistle](#whistling) does the same as the key.
- With ⇧, ⌥, ⌃ or ⌘ it doesn't end the talking: ⇧ Return is a new line in most chats.

## Where the words go

- Into the box the talking started in. When it started outside any box, into the one that has the cursor when the talking
  stops, in the same app.
- Never into a password box, and never into another box, tab or app that was picked meanwhile. Then the words are copied, and
  a note next to the pointer says so.
- Which box it is, the app in front says. The label of the box ("Message to Sam") and the address of its page count too, as
  some apps have one box for all chats. They are compared on the Mac, and not kept. When an app doesn't say which box has
  the cursor, only the app is checked.
- Into an app that MicDrop isn't allowed in, nothing can be typed. The words are copied, and the note says why. macOS asks
  about an app the first time you talk in it.
- When the app doesn't say that there is a box that takes the words, they are typed and stay on the clipboard too. Otherwise
  the clipboard is given back.

## Live typing

- **Hold** the shortcut, and the words are typed while they are said, one and a half to two seconds behind. Nothing is done
  to them: no clean-up, no translation, no shortening. Nothing is sent before it is clear that the key is held.
- A typed word is never taken back, so Esc leaves what is there.
- When the cursor isn't in a box, or the app doesn't say, the words show next to the pointer and are pasted at the end:
  loose letters can be shortcuts.
- In another box or app than the one it started in, typing stops, and all of it is copied. When the line breaks, the recording is
  used, as after a tap.

## Listening by itself

This, the whistle and [typing while you talk](#typing-while-you-talk) are in the card under **Advanced (have fun)**, which is
closed until it is clicked, and closed again the next time. All of them are off to begin with.

- **Listen in every text box**: when it is on, the cursor coming into a box is enough. MicDrop listens, no key is pressed. A
  second of silence, and what was said until then is written and typed, as after a tap. It goes on listening, so the next words
  follow in the same way. What is typed while someone talks, see [below](#typing-while-you-talk).
- Mochi is next to the arrow meanwhile, which stays, as this can take longer. There is no sound at the start. It is a mic drop
  when the listening ends in the middle of words, and when the shortcut ends it.
- Until someone talks nothing is sent, and nothing is kept in History. What is a voice, the Mac tells by itself, with the
  sound classifier of macOS: a fan, music or keys aren't one, however loud they are. Whoever is much softer than the one who
  talks, like a television in the back, doesn't keep a pause from being noticed. But people about as loud as you are written too.
- It listens as long as the cursor is in a box. What should listen now is looked at three times a second, so it follows quickly
  from box to box and from app to app, and nothing that is in the way for a moment keeps it off.
- It stops when the cursor leaves the box, when something else is clicked, also in apps that leave the cursor in the box then,
  while the card is open, and when nobody has said anything or touched the Mac for five minutes. What was being said is still
  written. While somebody types it waits, until just after the last letter.
- One press of the shortcut drops the mic, also when it is held, and what was said until then is written. It stays away then, in
  every box and every app, and after a restart too. The next press in a box calls it back, and it listens by itself again, there
  and in every box after it. The switch in the card also starts it anew.
- Where it couldn't listen by itself, as without a box or in a call, the shortcut is for talking as always, and it stays dropped.
- Esc drops what is being said, and the mic in the same way. While nobody talks, Esc is only for the app in front.
- When the microphone gives nothing any more, for example because another one was plugged in, it is opened again.
- Of a long quiet, only about the last 15 seconds go along with the words that follow.
- Only in boxes that take text, never in a password box. Not while another app listens and plays at the same time, as in a
  call.
- The app in front is asked which box has the cursor, three times a second, and only while this or the whistle is on, or
  while words are typed along after a tap.

## Typing while you talk

Two switches of their own under **Advanced (have fun)**. Both are off to begin with, and turning on **Listen in every text box**
leaves them as they are. They count after a tap on the shortcut, and while MicDrop listens by itself. With both off, what was said is
typed once, when the talking ends or at the pause. **Fix it when I pause** is only there while **Type while I talk** is on, as it puts right what that one typed.

- **Type while I talk**: what is said is typed along, in the language that everything is written in. Without **Always write in
  English** it comes word by word, as it was said. With it, what is said in English comes word by word too, and what is said in
  another language phrase by phrase: at the end of a sentence, at a comma after four words, after 0.7 seconds without a new
  word, or after 14 words. A phrase has to be whole before it can be translated, as other languages have another order of words.
- **Fix it when I pause**: after a second of silence the whole text is looked at once more, from the recording, with the same
  rules as after a tap: filling words and dropped thoughts go, corrections are carried out, and **Shorten what I say** counts.
  The result takes the place of what was typed along, but only the part that is different is typed again.
- After a tap, a pause doesn't end the talking. What is there is put right from the words that were heard, up to about 1,800
  letters, and once more from the recording when the shortcut is pressed again. Esc takes all of it away again. Each tap is a text of its own.
- After a tap where nothing can be typed along, as outside a box, the words show next to the pointer, and are typed at the end.
- While MicDrop listens by itself, a pause to think doesn't end a sentence. What is said next is looked at together with what is there already: always when the
  sentence wasn't over, and within 30 seconds when it was, up to about 600 letters. In History it is one entry.
- Only what MicDrop typed itself is ever changed, and only when it still stands there letter by letter. When the cursor
  goes somewhere else in the same box, it is put right where it stands, and the cursor stays where it went. When it was changed by
  hand, or another box has the cursor, all of it is copied instead.
- For 0.4 seconds after a click or a key nothing is typed or changed: nobody can tell where the cursor is by then.
- Boxes that don't tell what stands before the cursor get their text after the pause, as without this.
- An order isn't typed along. While it listens by itself, Esc takes away again what was typed along since the last pause.
- Without **Fix it when I pause**, what was typed along stays as it is, and only the last words are added.
- When only "um" or "hmm" was said, nothing is typed.
- The sound goes to OpenAI twice: as a stream while someone talks, and as a recording at the pause. Together that costs about five
  times as much as the recording alone. While it listens by itself, nothing is streamed until a voice is heard. After a tap it is
  streamed from the tap to the next one.

## Whistling

- **Whistle to press Enter**: when it is on, a whistle presses Return in the box with the cursor, so what is in it is sent.
  It works with or without listening by itself, and also while somebody types.
- What was said just before the whistle is typed first. When that fails, or the cursor went somewhere else, nothing is pressed.
- After a tap on the shortcut, and while it is held, a whistle [ends the talking](#return-ends-the-talking), as Return does.
- What is sent can't be taken back, so it has to be sure that it is a whistle. A soft one doesn't count, and a tune counts once.
  After half a second without a whistle the next one counts, so whoever sends one message after the other can go on whistling.
  Someone else's whistle, also one from the loudspeaker, does.
- For this the microphone is on as long as the cursor is in a box, and the mic in the menu bar is filled. The sound stays on
  this Mac and isn't kept. It is off in password boxes, in calls, after a click next to the box, once the listening was
  dropped, and when nobody has said anything or touched the Mac for five minutes. While somebody dictates with the shortcut, it stays on.

## Orders

- What starts with "mic drop" is an order: "Mic drop, turn this into bullet points." It works on the selected text, or else
  on the whole box with the cursor, and puts the result in its place. ⌘Z brings the old text back.
- "…and put it in my clipboard" copies it instead. So does a question, or text that can't be changed. With no text, it
  writes something new. "Mic drop, turn on English" changes a setting.
- Text on the screen is only read after "mic drop" was heard, and never in a password box. There are two exceptions: the
  letter before the cursor, which tells whether a space goes first, and what MicDrop has typed itself while someone talked, to see
  whether it is still the same. Both are compared on the Mac, and not kept.
- When the text changed meanwhile, it is left alone, and the result is copied.

## Mochi

- While it listens, the pointer is Mochi, a small microphone with a face. It opens its eyes when the microphone really
  works, its smile is the voice's wave, and the five lights in its handle climb with the voice.
- When the talking ends, it is a mic drop: Mochi falls, bounces with a soft thud and fades. The arrow is back, with
  "Writing..." next to it until the words are typed.
- With "Reduce motion" on it only fades, with a "pop".
- MicDrop never listens unseen. macOS can stop showing the windows of an app that thinks they are there, so while it listens
  MicDrop looks whether Mochi really is on the screen. When it isn't, Mochi gets a new window within a second. When that isn't
  shown either, MicDrop stops listening and writes what was said, as after another tap. Then it starts itself again once nothing
  is being written, at most once an hour, and until then it doesn't listen by itself. The card gets a new window in the same way.

## Card

- A click on the mic in the menu bar, or opening the app again, shows the settings, the shortcut and History on one card. A
  click elsewhere closes it, and so do ⌘Q and ⌘W. The shortcut goes on working.
- **Always write in English** translates everything that is said.
- **Dictionary** opens [your words](dictionary.md#your-words) in the place of the settings. It is `words.txt` in MicDrop's folder, one on each
  line, so it can be edited by hand too. Lines that start with # are notes, and stay.
- What is said is in History's own file from the first moment. When MicDrop is closed while it listens (a crash, or the Mac
  restarts), the recording is on the card the next time it opens, as "Not typed yet", and **Try again** copies its words. After
  a crash the last second or two can be missing.
- History can be turned off. Then what was said is deleted once it is typed or copied.

## Clipboard on the Mac

- ⌃⌘V, or the clipboard button on the card, shows what was copied in place of the settings. ⌃⌘V is only taken from other apps
  while the clipboard is on, and closes the card again.
- One list, favourites first. A click types the text into the box with the cursor, by the same rules as a dictation: into a
  password box nothing is typed, and the text is copied. The star and the pencil are next to it, and a right-click has the rest.
- Every copy is noticed within a second. What MicDrop itself puts on the clipboard isn't kept, and neither are files.
- macOS can ask before an app reads the clipboard. Then nothing is read, and the card has a button to the place that allows it.
