# Third-party material

MicDrop's own code is under the [MIT License](LICENSE). One bundled file is built from somebody else's work:

- **`DictationKeyboard/Tools/swipe/SwipeWords.bin`**, the words a swipe can become, comes from the English word list
  of Android's keyboard (LatinIME, `dictionaries/en_US_wordlist.combined.gz`). Copyright The Android Open Source
  Project, licensed under the [Apache License 2.0](licenses/Apache-2.0.txt). It has been changed: trimmed to 50,000
  words, swear words removed, chat words added, and stored in a different format (see
  `DictationKeyboard/Tools/swipe/build-words.py`).

Swipe typing was measured on FUTO's public swipe recordings (`futo-org/swipe.futo.org` on Hugging Face, MIT). They
are not included here.
