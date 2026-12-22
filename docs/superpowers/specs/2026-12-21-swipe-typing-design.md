# Swipe typing — design

Status: approved 2026-12-21, downloads included. Steps 1 to 3 are built and checked in the simulator; next is step 4, trying it on the phone.

## Intent
Type a word by gliding a finger across its letters without lifting, like SwiftKey's Flow, inside MicDrop. On the phone only: no network, no cost.

**Goals**
- Swipe a word, lift, and it is typed. Taps and swipes mix freely, with no mode to switch.
- A wrong guess costs one tap: the next best words are in the suggestion bar.
- Fast tapping feels exactly as it does today.

**Non-goals for version 1:** several words in one stroke (sliding through the space bar), pausing on a letter to double it, romanised Nepali or Hindi, swiping on the number and symbol pages.

**It fails if** tapping gets slower or a fast tap turns into a swipe, or the keyboard is killed for memory.

## What the research settled
- It is workable: SwiftKey, Gboard and Grammarly ship swipe typing in iPhone keyboards. We found no public Apple API for QuickPath, so the matching has to be ours.
- iOS can check or complete a given word but can't list its words, so MicDrop needs its own word list.
- Keyboards are killed at roughly 60–70 MB. MicDrop uses about 39 MB, with a peak of 42.

## Approaches

| | Accuracy on real swipes (first / top three) | Size | Notes |
|---|---|---|---|
| **A. Compare paths** (recommended) | about 80–82% / 90% | word list, about 1 MB | No training; every guess can be explained; can be tuned to this keyboard |
| B. Small neural model (OpenSwipe, MIT) | about 91% / 95%, but 80% first on another group's swipes | + 2 MB | Built for Android; needs porting to Swift |
| C. Someone else's engine | — | — | Nothing ready-made in Swift was found; several others are GPL |

These figures come from different test sets, so compare them loosely. In some, every tested word was in the dictionary, which flatters the result.

**Recommendation: A, with B as the upgrade** if A stays under about 85% on the user's own swipes. The touch handling, trail, word list, suggestions and test runner are the same for both, so A is not wasted.

## Behaviour
1. **Start:** on a letter key, on the letters page only. The pressed look and popup go away and a thin trail follows the finger.
2. **While swiping:** the suggestion bar shows the best guesses so far. Nothing is written to the app until the finger lifts.
3. **Lift:** the best word is typed with a space after it, using the same automatic space as a tapped suggestion: a full stop or comma moves in front of it, and a tapped space isn't doubled.
4. **Suggestions:** the bar shows the next best words. Tapping one replaces the word just swiped.
5. **Backspace right after a swipe** removes the whole word and keeps the alternatives on show. After that it deletes letters as usual.
6. **Capitals:** shift at the start of the swipe gives "Word", caps lock gives "WORD".
7. **Double letters and apostrophes** need nothing special: "helo" gives hello, "dont" gives don't.
8. **Second finger:** before a swipe has begun, today's rollover applies. During one, the word is finished first.
9. **Cancelled by iOS:** nothing is typed.
10. **Settings:** an on/off switch. Off while VoiceOver is running. With Reduce Motion the trail doesn't fade.
11. **Swear words** are never guessed from a swipe unless the user has typed them before (learned words).

## Tap or swipe
A touch becomes a swipe only when all of these hold; otherwise it stays a tap:
- it began on a letter;
- it has left that key and is at least 1 key width from where it began;
- this happened within 0.5 s of touching down (true of 99.5 to 100% of the recorded swipes);
- if a letter was tapped in the last 0.5 s, stricter limits apply (6 key widths and 0.3 s, easing to normal), as in Android's open-source keyboard. This protects fast two-thumb typing.

Neighbouring-key words (we, as, er) look like a tap that slid, so in version 1 they are tapped.

## Matching (all in `DictationCore`, pure and tested)
Distances are in key pitch (key width plus gap).
1. Collect points from the touch's coalesced samples; resample to 32 evenly spaced points.
2. Keep words whose first letter is among the 4 keys nearest the start, and last letter among the 4 nearest the end.
3. Drop words whose ideal path is much shorter or longer than the swipe, or that need a letter the path never came within about 1.5 keys of.
4. Compare the paths point by point, allowing a little stretch (banded dynamic time warping, ±3 points) and ignoring the first 0.45 key of error.
5. Add how common the word is, the user's own words (`LearnedWords`), contact names, and what usually follows the previous word (`CommonWords.following` and learned pairs).
6. Return the best four. Words on the same path (pot, pit, put) always bring each other along.

The guesses shown during a swipe are found off the main thread, one at a time. The last one is found at once when the finger lifts, so a key tapped right after can't get in first. The research agent's rough Mac test took about 1 ms per swipe with 50,000 words (3 ms at worst 5%). To be measured on the phone.

**Word list:** the top 50,000 or so of Android's open-source English list (Apache 2.0), built by a script into one read-only file of about 0.7 MB. It is memory-mapped, which Apple says doesn't count as the app's own memory. Ideal paths are worked out per swipe, never stored (all of them would take about 25 MB). The list is from around 2013, so chat words need checking; wordfreq (2021, CC BY-SA) is the fallback.

## Measuring before it reaches the phone
A Mac command-line runner replays real recorded swipes through the same code and reports first-guess and top-three accuracy, missing words, and time per swipe.
- Data: FUTO's public swipe recordings (MIT licence), made with fingers on phones. Used on the Mac for testing only; never added to the repo or the app.
- Tune on one part; keep another part unseen for the final number.
- **Gate:** at least 78% first and 88% top three on the unseen part before any keyboard work. Below that, stop and look at approach B.
- **Result, 2026-12-21:** on the unseen part, 86.3% first and 92.6% top three (28,044 swipes, `dev.jsonl`), and 86.0% and 95.1% on casual wording (11,272 swipes, `swipe2.jsonl`). 1.5 ms per swipe at worst 5% on the Mac. Swipes the recording marked as bad, single letters and paths shorter than a key are left out. With the previous word, as the keyboard uses it: 86.4% and 92.6%, 86.3% and 95.2%. Tuning changed three numbers above: 8 end keys instead of 4, 0.3 key of free error instead of 0.45, and the first letter weighs most.
- **After the first try on the phone ("What the hell" came out as "help"):** the first test had no typing history, and with one the habit boost overruled clear swipes, more so the more was typed. It is now a tie-breaker. The list's formal ranks are lifted for everyday chat words (`CommonWords`), time spent on letters counts, and a pause on a letter asks for the double one (too, not to). Unseen half, with 1,200 typed messages of history, casual wording: 84.0% to 86.6% first, double-letter words 70.0% to 78.7%.
- **Romanized Nepali (2026-12-22):** no starter list (its spellings weren't the user's). Dictations now teach words too, once per dictation, trusted after two; a spelling the user types replaces dictation's (cha, not chha). `OwnWords` reads the language from the five words before the swipe. With about 350 Nepali words learned, English on recorded swipes is unchanged (86.9% first, unseen half); Nepali on made-up swipes goes from 77.7% to 84.3% first.

## Risks
| Risk | Answer |
|---|---|
| iOS may delay touches at the left edge (Q, A) by up to a second, reported by developers on real phones | Test on the phone first. MicDrop already turns off that delay for taps |
| Fast typing mistaken for a swipe | The rule above; count false swipes on the phone (counts only, never text) |
| Bottom-row swipes interrupted by the home gesture | Test on the phone; a cancelled swipe types nothing |
| Memory | Memory-mapped list, nothing precomputed. Measured in the simulator: 38 MB before, 36 to 37 MB while swiping. Reopening the keyboard used to add about 1 MB each time (not from swiping); fixed, it stays at 34 to 36 MB |
| Words that share a path | Alternatives in the bar; context from the previous word |

## Build order
1. **Word list and matcher** in Core, with the Mac runner. Stops at the gate above.
2. **Phone check:** swipe detection and trail only. Look at edge delay, sample rate and false swipes.
3. **Typing:** insert, automatic space, alternatives, backspace, capitals, settings switch.
4. **Tune** on the phone with the user. An optional practice screen in the app could record swipes of words it shows, kept on the phone.
5. **Later:** sliding through the space bar, double-letter pause, the neural model, romanised Nepali.

## Downloads that need the user's OK
| File | From | Size | Where it goes |
|---|---|---|---|
| `en_US_wordlist.combined.gz` | Android open-source keyboard (android.googlesource.com) | 883 KB | Trimmed into the app |
| `dev.jsonl` | Hugging Face, `futo-org/swipe.futo.org` | 304 MB | Mac only |
| `swipe2.jsonl` (casual wording) | same | 105 MB | Mac only |
| `qwerty.json` (key positions) | same | 5 KB | Mac only |

## Sources
- Matching: SHARK2 (pokristensson.com/pubs/KristenssonZhaiUIST2004.pdf); OpenSwipe (github.com/itsdestin/openswipe); FUTO paper (arxiv.org/pdf/2606.25247); Google (arxiv.org/pdf/1704.03987)
- Behaviour and touch: Microsoft's Flow support page; Android LatinIME source; Apple's custom keyboard and coalesced touch documentation; Apple developer forum thread 654645; Grammarly's engineering blog
- Data: huggingface.co/datasets/futo-org/swipe.futo.org; github.com/rspeer/wordfreq; WWDC18 session 416 (memory)
