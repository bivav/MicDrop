# Fix

Corrects typos in the whole message. It never writes other sentences: that is [Polish](#polish).

## Button

A grey circle beside the mic, as high as the mic. It is always there, and dimmed when there is nothing to fix (fewer than a
few letters, or a password).

On the iPhone it is the first of the [three dots](clipboard.md#button-in-the-strip), above Clipboard, so that the suggestions have
its room. It is dimmed there when there is nothing to fix, and while the row of styles is open. The word suggestions share their
room by the length of the words, all in one size, and when not all of them can be read, the best stay.

## Fix and undo

- Takes the whole message around the cursor, or the part near the cursor when it is very long. While it works, "Fixing…"
  shows. On the iPhone the menu closes and light runs along the three dots, and the star and Undo wait.
- Only typos, spelling and punctuation change. Words, tone and Nepali or Hindi in English letters stay.
- Every word is checked. One that doesn't exist becomes the word that was meant ("fices" is "fixes"), unless it is a name,
  slang, or Nepali or Hindi.
- It never adds an em dash (—). One that was typed stays.
- An answer that isn't a correction (a reply, a rewrite) is refused, and nothing changes.
- **Undo** then takes its place and puts back exactly what was there, until the text changes. On the iPhone it is behind the three
  dots, for everything: see [Undo and redo](typing.md#undo-and-redo).
- Typing while it works stops it. Text that changed meanwhile is never overwritten.
- Attached pictures in the text are never deleted.

## Polish

- On the iPhone the star, left of the three dots, opens the row with [Balanced and Polish](restyle.md#balanced-and-polish). There
  Polish rewrites the message so it reads well (`shared/data/prompts/polish.txt`), in the same language and with the same meaning.
- Names, numbers, times, links and @names stay. An answer that lost a number or a link, or is far shorter or longer than the
  message, is refused, and nothing changes.
- Everything else is as above: stopping when the user types, long messages, pictures. Raw, in the row, brings the text back.
