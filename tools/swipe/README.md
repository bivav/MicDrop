# swipe

Tools for swipe typing. The matcher itself is written twice: `core/swift/Sources/DictationCore/Typing/SwipeDecoder.swift` and `core/kotlin/src/main/kotlin/com/bivav/micdrop/core/SwipeDecoder.kt`.

- `shared/data/swipe-words.bin`: the 50,000 words a swipe can become. Built from the English list of Android's open-source keyboard (LatinIME, Copyright The Android Open Source Project, Apache License 2.0), trimmed, without swear words or the slurs in `left-out-words.txt`, plus `extra-words.txt`.
- `build-words.py`: rebuilds it. Source: `dictionaries/en_US_wordlist.combined.gz` in android.googlesource.com/platform/packages/inputmethods/LatinIME.
  `python3 -I tools/swipe/build-words.py en_US_wordlist.combined.gz shared/data/swipe-words.bin`
- `eval`: replays recorded swipes through the matcher on the Mac and prints how often the right word came first and in the top three.
  `cd tools/swipe/eval && swift run -c release swipe-eval ../../../shared/data/swipe-words.bin dev.jsonl swipe2.jsonl`
  Add `--tune` to search for better settings, `--misses 40` to see wrong guesses, `--context` to use the previous word as the keyboard does, `--learn 400` to start with that many typed messages, `--word hell,doubles` to see single words, `--nepali tools/swipe/eval/nepali.txt` to learn romanized Nepali from half of those messages and swipe the other half (made-up swipes: nobody has recorded real ones).
- `compare`: replays recorded swipes through both cores and stops at any guess that differs. Run it after changing either matcher.
  `tools/swipe/compare dev.jsonl swipe2.jsonl`

The recordings are FUTO's public swipes (huggingface.co/datasets/futo-org/swipe.futo.org, MIT): `dev.jsonl` and `swipe-2/swipe2.jsonl`. Keep them out of the repo. Recording sessions are split in two: tune on one half, judge by the "UNSEEN" half.
