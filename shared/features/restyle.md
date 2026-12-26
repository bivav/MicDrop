# Other styles

Changes the last dictation without saying it again.

## Offer

After a dictation, the voice screen and the strip show Raw · Light · Balanced · Polished, with the one used filled in. They
go away after `restyleOffer`, when something is typed, when the text changes, or when the box changes.

## Change

- Tapping one replaces exactly the text that was typed, and nothing else. Its spacing is worked out again.
- While OpenAI is working on it, that chip shows a spinner and the others are dimmed.
- Going back to a style already seen is instant and gives the same text. Raw never asks OpenAI.
- If the text was changed meanwhile, it is left alone and a message says so.

## Balanced and Polish

The iPhone has three styles, and the same three everywhere: Raw, Balanced and Polish. The row after a dictation is ✕ · Raw ·
Balanced · Polish: four buttons of glass, only as wide as their words, at the left edge of the strip. One tap on an option writes it.
What is chosen is filled with the accent colour, and the fill flows from one to the other. There is no star meanwhile.

The star opens the same row for text that was typed by hand, or that was there before. Opening it changes nothing, asks nothing
and doesn't move the cursor.

- **Raw** is the words as they were said, or the text as it was typed. It never asks OpenAI.
- **Balanced** and **Polish** rewrite the whole message (`shared/data/prompts/balanced.txt`, `polish.txt`). Balanced starts from what
  was said or typed, so it has all of it. Polish starts from the message as it was written first.
- What is chosen is also how the next dictation is written, and what the pill says once the row is closed. See
  [Levels](dictation.md#levels).
- **One more tap** on Polish, when it is chosen already, writes its next version from the one before: Polish, Polish²,
  Polish³. When there is no next step, a message says so and nothing changes. On Raw and Balanced it does nothing.
- Every version is remembered while the row is there: coming back to Polish² shows it at once, without asking OpenAI. They are
  only in memory, never in a file.
- Raw and Undo bring the message back.
- Nepali and Hindi words keep the spelling the person uses: "k cha" is neither a typo nor shorthand.
- An answer that lost a number, a link or a @name, or that can't be the same message, is refused, and nothing changes. The words
  as they were said may lose one: "at 10:30, no wait, 11:15" is "at 11:15". From then on it is written, and has to stay.
- While OpenAI is working on it, light runs along the words of that option and the others are dimmed.
- The row comes out of the star, or of the pill after a dictation, as one drop of glass that parts into the four buttons. The star
  turns into the cross. A tap within `doubleTapMic` after that, or after a tap on the same option, does nothing: a double tap is one step.
- **✕** closes the row at once and leaves the text as it is. While something is being written, it stops it.
- **Undo** and **Redo** take the row along: its number and what is chosen fit the text again. See
  [Undo and redo](typing.md#undo-and-redo).
- Otherwise the row goes away as above, but not by time once something was written for it, or when the star opened it.
