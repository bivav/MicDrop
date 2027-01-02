# Clipboard

Text that was copied, to use again. Off until it is turned on.

## Keep what is copied

- Text only. What is only spaces, or longer than 10,000 UTF-16 units, isn't kept. The text is kept exactly as it was copied.
- The newest is first. Copying the same text again moves it up, and it isn't there twice.
- The last 100, for 30 days. Favourites don't count, and stay until they are deleted.
- One that was deleted doesn't come back while it is still on the clipboard: each copy is looked at once.
- A file that is damaged is set aside, never written over: the favourites may still be in it. It goes with the next clearing, or
  after 30 days.
- `ClipboardStore` does this for every app, by `shared/examples/clipboard.json`.
- Android and the Mac notice every copy while MicDrop runs. An iPhone keyboard can't: it looks each time it opens, and while it
  is open, so only the last copy made before that is kept.

## Turn it on

- Clipboard is always there, behind the three dots of the strip. While it is off, the panel says what it does, with a button that turns it on. The
  switch is in the [Clipboard tab](#clipboard-tab) too.
- Turning it on keeps what is on the clipboard now. Turning it off stops keeping copies. What is there stays, and can be used
  and cleared.
- Nothing is read while the switch is off.

## iPhone asks once

- iPhone asks before an app reads the clipboard, once for each copy, also for one made on the user's Mac. "Paste from Other Apps" set
  to Allow in Settings > Apps > MicDrop stops that for good. No app can set it, or see what it is set to.
- So MicDrop notices the question: iOS makes the app inactive for it while the copy is being read. From then on nothing else is read by
  itself, so one question is all there is, whatever the answer was. The panel says why nothing is kept, and the tab in the app how to change it.
- The button in the tab opens MicDrop's page in the iPhone's settings. Back from there, the app or the keyboard, whichever is first,
  reads the last copy to see whether iOS still asks. If not, everything copied is kept again, that copy as well.
- It can be allowed without that button too, and iOS tells nobody. So opening Clipboard, the panel or the tab, reads what was copied
  since, once for each copy. If iOS doesn't ask any more, everything is kept again.
- Going to another app while a copy is read isn't a question. A read that fails without one stops nothing: the next copy is tried
  again, and only two in a row count as a question. Until one can be read, the panel and the tab say why nothing is kept.
- Turning the switch on is asking for it, so then iOS may ask once more.
- A copy from the user's Mac takes a while, and can fail to arrive. That isn't taken for a question.

## Panel

- Stands in for the keys, all of them: it has no bar below. In the strip, from the left: a back arrow to the letters,
  "Clipboard", and at the right end the bin and the mic, `stripButtonGap` apart. A message takes the room of the title.
- Scrolls up and down. Favourites first, the newest favourite at the top, then the recent ones. There are no headings: the star
  says what is a favourite. Two columns. Each card is as high as its text, up to `clipCardLines` lines, and goes in the column
  with more room. A few words or a number are large. A link shows its site, a mail address and a phone number their sign, and a
  colour itself. Nothing is opened or loaded for that.
- A tap types the text where the cursor is, exactly as it is, and goes back to the letters. Typing it teaches the learned words
  nothing, and isn't cleaned up or sent anywhere. What was typed before it is learned, as before a dictation.
- The bin clears the recent ones after asking, over the panel. Favourites stay. It is dimmed when there is nothing recent.
- A card stays in its column while the panel is open. The first cards come one a little behind the other.
- The question of the bin is a menu that grows out of it. The cards then fly into the bin.
- While nothing is there, it says why, with the button that turns it on where that is all it takes.
- Going to a password box closes the panel, and an edit without saving it.

## Clipboard tab

- A page of the app, next to Home, like the one of [History](history.md). The favourites first, then the recent ones,
  in two groups without titles, each text up to three lines, with when it was copied.
- A tap copies one, and says so in its row. A swipe to the left has Favourite, Share and Delete, and holding one has these, Copy
  and [Name…](#names).
- What is copied there moves up, like any other copy: not under the finger, but the next time the page opens.
- While iOS asks about every copy, a group above them says how to stop it, with the button that opens the iPhone's settings, and the
  tab has a badge. While nothing is there, all of the page says it.
- The menu has the switch and "Clear Clipboard", which asks first and leaves the favourites. A damaged file that was set aside goes too,
  also when nothing else is there. While it is off and texts are there, the
  switch is above them, too.
- Above the switch, the menu says where copies are kept, and for how long.
- Opening the page keeps what was copied last, as opening the keyboard does.

## Favourites, edit and delete

- Holding an item for `clipHold` offers Favourite, Edit and Delete, the last in red. A tap elsewhere closes it.
- That is a menu, on the iPhone iOS's own. It grows out of the card and goes back into it. Only then does the card get its star and
  glide to its place, over the others, or shrink away.
- A favourite moves to the top. One that no longer is goes to the top of the recent ones, so it isn't gone at once for its age.
- An item that was edited keeps its place. When it becomes the same as another one, they become one, and it is a favourite if
  either was.

## Names

- A text can have a name, such as "Home address". It doesn't need one: what a favourite is, the phone
  [sees by itself](orders.md#type-a-saved-text), and its row says so. A name is given in the [Clipboard tab](#clipboard-tab): hold a
  text and pick Name…. The plus writes a new text there, with or without a name, also while copies aren't kept.
- The field for a new text grows with it, and keeps its lines, also those of a text that is pasted there.
- A text with a name is a favourite, and so is one that was written there: they stay until they are deleted. One that no longer is a
  favourite loses its name. Writing one never makes the oldest copy go.
- A name is on one text. Given to another, it goes there. Capitals, spaces and hyphens make no other name; everything else does, so
  "Work 🏠" and "Work 💼" are two. It has up to 40 characters.
- The row and the card show the name, with the text below. A tap types or copies the text, never the name.
- Editing the text keeps its name. When it becomes the same as another one, the name of either stays.
- "Mic drop, enter my home address" [types it](orders.md#type-a-saved-text).
- Names are kept with the texts, on the device. The texts are never sent anywhere. The names, and what a favourite is ("Address"), only
  go to OpenAI with an order that starts with "mic drop".

## Edit in the keyboard

- In place of the strip: ✕, "Edit" and ✓, and below them the text in a field. The keyboard is one row taller meanwhile
  (`clipEditor`), so all the keys stay. The cursor starts at the end.
- The keys type into the field. Nothing typed there reaches the app, the suggestions, the learned words or OpenAI. A tap in the
  text moves the cursor, and it scrolls. Return is a new line, whatever the app's box wants.
- Capitals and the double space work as in an app. There are no suggestions and no swiping.
- The emoji key opens the emoji panel under the field, without search and clipboard button. Its emoji go into the text.
- ✓ saves, ✕ leaves it as it was, and both go back to the panel. ✓ is dimmed while there is only space in it. Closing the
  keyboard leaves it as it was.
- The card becomes the field, and the field its card again: both ways it is one movement, together with the bar.
  With Reduce Motion, or animations off on Android, everything is just there.

## Private

- Kept on the device, in the app's own storage, and out of backups. Never sent anywhere, and never logged.
- What an app marks as secret isn't kept: `EXTRA_IS_SENSITIVE` on Android, and `org.nspasteboard.ConcealedType`, `TransientType`
  and `AutoGeneratedType` on the Mac. iPhone has no such mark, and the menu of the tab says so.
- No clipboard button in password boxes.

## Button in the strip

- The style pill on the left. On the right the star, three dots and the mic: circles of `stripMic`, `stripButtonGap` apart, the mic
  last. There is no hint text between them.
- Behind the three dots are Fix, Clipboard, Undo and Redo. They stay while suggestions or the row of styles are there; only a message,
  a dictation and the clipboard itself need their room. Not in password boxes. The bar of the emoji panel has a clipboard button too.
- A tap on them opens a small container over the keys, which grows out of them. Undo and Redo leave it open. A touch anywhere else only
  closes it: no key is typed and no button pressed. Each dot becomes one of the last three, with Fix above them.
- The language that is [always written in](settings.md#always-write-in) is below them, under a line, and last
  [MicDrop Settings](settings.md#from-the-keyboard). All six rows fit over the keys (`menuRow`) while the phone is upright.
