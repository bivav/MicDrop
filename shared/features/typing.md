# Typing

## Keys

- Four rows, 277 high with the strip: three rows of letters, and 123 · emoji · space · full stop · return. The numbers are behind
  123, and rarer signs behind #+= there. The layouts are in `shared/design/layouts.json`.
- A letter is typed when the finger lifts, on the key it is over then. A bubble shows it above the finger.
- When a second finger lands, the first one's letter is typed first, so fast typing keeps its order.
- A tap in a gap or near an edge goes to the likelier letter, going by the one before. A tap well inside a key always types
  that key.
- Shift and delete act on press, after `holdArming`, so that a swipe in from the edge of the screen does nothing.

## Shift and capitals

- A sentence starts with a capital, where the app wants that.
- Shift capitalises one letter, two quick taps (`doubleTapShift`) lock it, and holding it keeps capitals until it is let go.

## Space

Two quick spaces (`doubleSpace`) after a word make a full stop. After a picked suggestion or a swiped word, the space is
already there: a space or punctuation doesn't add another.

## Delete

Takes away a whole character, also an emoji made of many parts. Held, it repeats, then takes whole words. It goes on over empty
lines, also in apps that show the keyboard nothing after a return, and stops when nothing is left.

## Undo and redo

Behind the three dots of the strip. Neither phone lets a keyboard use the undo of the app, so MicDrop remembers what it did itself (`EditHistory`).

- One step is a word with the space after it, everything that was deleted in one go, a dictation, a copied text, one
  correction of Fix, or one rewrite of the star. A correction inside the word being typed belongs to that word. Quick taps are all done.
- Redo does the last undone step again, until something else is typed.
- Only when that text is still right before the cursor. When it was sent, changed by the app, or the cursor is elsewhere, the button
  is dimmed and nothing is touched.
- For one box, up to 200 steps, only in memory, and gone when the keyboard closes. Nothing is remembered in password boxes.

## Return

Sends, searches or goes on where the app asks for that, and is then filled with the accent colour. Otherwise it starts a
new line.

## Boxes for numbers

A box for numbers opens on the numbers, and the next one for writing on the letters. Where the user goes from there stays.

## Without keys

A switch under [Advanced](settings.md#advanced), off to begin with. The keyboard is only its bar then, 56 high: for who hardly types.

- In it, from the left: the keyboard button, the style, the star, the three dots, Return, Delete and the mic. While somebody talks,
  only what is needed for that.
- The keyboard button opens all the keys, until it is tapped again or the keyboard closes. With the emoji open it puts those away too.
- The bar stays where it is, and the keyboard only grows for what needs the room: the three dots open upwards, and the clipboard is as
  tall as ever. A text on the clipboard is edited with all the keys.
- It grows and gets lower together with the bar, so nothing empty is above that when the keys, the emoji or the clipboard come and go. It
  slides on Android. iOS can't slide the height of a keyboard, so there it changes at once, and only the keys rise a little.
- The row to change the style leaves room for only one of Return and Delete on most phones: Delete stays.
- A phone too narrow for all of them has no style in the bar: it is still in that row, and with all the keys. The same goes for an iPhone
  with a home button, which has the button for the next keyboard in that place.
- Mochi has no keys to land on. It falls out of the keyboard.
- A box for passwords has all the keys on Android, and no button for them: the mic is off there. The iPhone shows its own keyboard.

## Boxes for passwords

Plain typing only. The mic is off, also when a dictation or a message ends while the user is in one.
