# Orders

"Mic drop, translate this into English": what starts with "mic drop" is an order about the text in the box. It isn't typed. The Mac has
[orders of its own](mac.md#orders).

## Say it

- Tap or hold the mic, and begin with "mic drop". `Trigger` knows it on every app, also with "hey" or "um" before it, in Hindi letters,
  and what the speech model hears for it now and then ("My drop,"). Anywhere else in a sentence they are only words.
- "Mike, drop the kids at school" and "my drop-off is at 5" are no orders: only a space or a hyphen stands between the two words, and a
  hyphen after them is no pause.
- "Mic drop is a nice keyboard" begins so too, but asks for nothing: OpenAI says so, and it is typed as every dictation.
- While [Raw is typed as it is said](dictation.md#raw-is-typed-while-it-is-said), the first words wait until they can't be "mic drop"
  any more. Nothing of an order is typed.
- The dots in the mic move until it is done, and ✕ stops it. No row of styles follows: there is no dictation it could be for.
- What can't be done changes nothing, and a message says why: it needs more than writing here (sending, opening an app), there is no
  text, or text is selected.
- History keeps what an order wrote, below the order itself. An undo or redo isn't kept. When an order can't be done, OpenAI couldn't be
  asked, or the user went to another box, only its words are there, and trying it again from History writes them as a dictation. So
  nothing is lost that was no order after all.

## Change the text

- It works on the whole text in the box, wherever the cursor is, and puts the new one in its place. As with Fix, a very long text is
  only read around the cursor.
- "Make this formal", "translate this into Hindi", "make it shorter", "add that I'll be late": the prompt is `shared/data/prompts/order.txt`.
  In an empty box it writes something new: "write that I'm busy today".
- A translation into Hindi or Nepali is in Devanagari, as with "in Hindi" at the end of a dictation. "Into Hinglish" or "in English
  letters" is in those. Something new is in the language that is [always written in](settings.md#always-write-in), if there is one.
  Otherwise new Hindi and Nepali is in English letters, as every dictation, unless the order asks for others.
- The text only goes to OpenAI after "mic drop" was heard, and only for that order. That of a box for an address, a code, a name to log in
  or a number is never read.
- When it was changed meanwhile, or the user went to another box, it is left alone. Only a whole answer takes its place.
- On the iPhone the text is read by moving the cursor through it. When nothing takes its place, the cursor goes back to where it was: a sentence that
  is no order is typed there, and undo finds what was written there. On Android it never moves.
- The new text teaches the learned words nothing. What was typed by hand before it is learned.

## Undo by voice

- "Mic drop, undo" and "mic drop, redo" do one step, the same as [behind the three dots](typing.md#undo-and-redo): a dictation, a rewrite, an
  order, or what was typed. "Undo karo" works too.
- That is done on the phone: only the sound goes to OpenAI. Said in other words ("go back to how it was"), OpenAI says what is meant.
- When there is nothing to undo, a message says so.
