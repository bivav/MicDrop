# Orders

"Mic drop, translate this into English": what comes after "mic drop" is an order about the text in the box, or for a new one. It isn't
typed. The Mac has [orders of its own](mac.md#orders).

## Say it

- Tap or hold the mic, and say "mic drop" and what to do. `Trigger` knows it on every app, also with "hey" or "um" before it, in Hindi
  letters. The speech model is told to listen for it, as for the [names](settings.md#names), and for "Mike dropped", or it would hear "mic drop"
  there too. Where it writes "make drop" or "my drop" all
  the same, that counts too, at the start and after a pause.
- "Mike, drop the kids at school" and "my drop-off is at 5" are no orders: only a space or a hyphen stands between the two words, and a
  hyphen after them is no pause.
- It works in the middle of talking too: "I'll be there at six. Mic drop, make it polite." The words before it are written as a dictation,
  at the cursor, and belong to the text that the order is about. When the order changes nothing or fails, they are typed all the same.
  Before "redo", that comes first and then the words. An order that takes them back, as "undo" does, leaves them in History.
- "Mic drop" and nothing more: a message asks what to do, and what is said next, within 15 seconds, is the order. A cough between the
  two doesn't count.
- "Mic drop is a nice keyboard" and "we named the app Mic Drop" ask for nothing: `Trigger` leaves out what only talks about it, OpenAI
  says so of the rest, and it is typed as every dictation. So is a sentence that ends with it: "he won the debate, mic drop".
- All of this is the same in every app: `shared/examples/orders.json` has the sentences.
- While [Raw is typed as it is said](dictation.md#raw-is-typed-while-it-is-said), the first words wait until they can't be "mic drop"
  any more, and so does a "mic" later on. Nothing of an order is typed.
- The dots in the mic move until it is done, and ✕ stops it. No row of styles follows: there is no dictation it could be for.
- What can't be done changes nothing, and a message says why: it needs more than writing here (sending, opening an app), or there is no
  text.
- History keeps what an order wrote, below the order itself. An undo or redo isn't kept, nor "mic drop" alone. When an order can't be
  done, OpenAI couldn't be asked, or the user went to another box, only its words are there, and trying it again from History writes them
  as a dictation. So nothing is lost that was no order after all.

## Change the text

- It works on the selected text, or else on the whole text in the box, wherever the cursor is, and puts the new one in its place.
- Up to 10,000 letters of it are read. Of a longer text the end is changed, and a message says so. A longer selection stays as it is, and a
  message says that, too.
- iOS shows a keyboard only ten words or a sentence of a text, so it is read by moving the cursor through it. That takes one to three
  seconds for 5,000 letters. Of a long selection iOS tells only the first and the last sentence: it is found and read in the same way.
  Android tells all of it at once.
- "Make this formal", "translate this into Hindi", "make it shorter", "add that I'll be late": the prompt is `shared/data/prompts/order.txt`.
- In an empty box it writes something new, however little they say: "write a good message", "tell Ram I'm late", "ideas for a gift". When
  there is a text already and the new one is about something else, it goes below it.
- "Delete everything" empties the box. The answer to a question about the text ("what does this mean?") is copied, and the text stays.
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
