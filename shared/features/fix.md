# Fix

Corrects typos in the whole message. On the iPhone it polishes it: see below.

## Button

A grey circle beside the mic, as high as the mic. It is always there, and dimmed when there is nothing to fix (fewer than a
few letters, or a password).

## Fix and undo

- Takes the whole message around the cursor, or the part near the cursor when it is very long. While it works, "Fixing…"
  shows.
- Only typos, spelling and punctuation change. Words, tone and Nepali or Hindi in English letters stay.
- An answer that isn't a correction (a reply, a rewrite) is refused, and nothing changes.
- **Undo** then takes its place and puts back exactly what was there, until the text changes. On the iPhone it is behind the three
  dots, for everything: see [Undo and redo](typing.md#undo-and-redo).
- Typing while it works stops it. Text that changed meanwhile is never overwritten.
- Attached pictures in the text are never deleted.

## Polish

- On the iPhone the button is a star, left of the mic. It opens the row with [Shorten and Polish](restyle.md#shorten-and-polish). There
  Polish rewrites the message so it reads well (`shared/data/prompts/polish.txt`), in the same language and with the same meaning.
- Names, numbers, times, links and @names stay. An answer that lost a number or a link, or is far shorter or longer than the
  message, is refused, and nothing changes.
- Everything else is as above: stopping when the user types, long messages, pictures. Raw, in the row, brings the text back.
