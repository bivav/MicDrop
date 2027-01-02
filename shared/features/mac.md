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
  Esc while it listens. It sees no other key. ⌥, ⌘ or ⌃ alone can't be reserved: that needs access to all apps, and the
  card says so.
- While it listens, a click on the mic in the menu bar ends the talking too. That also works when a password box has the
  cursor by then.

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

## Orders

- What comes after "mic drop" is an order: "Mic drop, turn this into bullet points." It works on the selected text, or else
  on the whole box with the cursor, and puts the result in its place. ⌘Z brings the old text back.
- [In the middle of talking](orders.md#say-it) too, with a tap and while holding, and "mic drop" alone waits for the order.
- "…and put it in my clipboard" copies it instead. So does a question about a text, or text that can't be changed. "Mic drop, turn on
  English" changes a setting.
- In an empty box it writes something new, however little they say. When there is a text already and the new one is about something else,
  it goes below it. "Delete everything" empties the box.
- Some apps don't tell what is in their box, such as Google Docs. Only when an order needs a text there, all of it is selected and
  copied, as with ⌘A and ⌘C, and the clipboard is given back.
- Text on the screen is only read after "mic drop" was heard, and never in a password box. The one exception is the letter
  before the cursor, which tells whether a space goes first.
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
  is being written, at most once an hour. The card gets a new window in the same way.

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
