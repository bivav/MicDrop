# Swipe typing

Slide over the letters of a word, then lift. Can be turned off in Settings.

## Recognise a swipe

A quick slide off the first letter is a swipe, and a tap that slipped isn't. Right after another letter it has to go
farther, so that fast typing isn't taken for one. A line follows the finger for `trailLength`.

## Guess the word

- Candidates come from `shared/data/swipe-words.bin`, the learned words and [your words](dictionary.md). The path decides first, then how common
  the word is, then the words before it (which also tell Nepali from English).
- Resting on a letter asks for it twice ("to", "too").
- Swear words are never guessed. Both cores give the same guesses: `shared/examples/swipe.json`, and 74,690 recorded swipes.

## Type the word

It gets a space before it when it follows a word, and a capital at the start of a sentence. The other guesses show on the
strip: tapping one swaps it. The first ⌫ takes the whole word back.
