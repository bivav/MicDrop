# Third-party material

MicDrop's own code is under the [MIT License](LICENSE).

## In both phone apps


- **`shared/data/swipe-words.bin`**, the words a swipe can become, comes from the English word list
  of Android's keyboard (LatinIME, `dictionaries/en_US_wordlist.combined.gz`). Copyright The Android Open Source
  Project, licensed under the [Apache License 2.0](licenses/Apache-2.0.txt). It has been changed: trimmed to 50,000
  words, swear words removed, chat words added, and stored in a different format (see
  `tools/swipe/build-words.py`).

## In the Android app

These libraries are under the [Apache License 2.0](licenses/Apache-2.0.txt). Their code is unchanged, apart from what
building a release leaves out:

- AndroidX and Jetpack Compose, copyright The Android Open Source Project
- Kotlin, its coroutines and serialization libraries, and its annotations, copyright JetBrains s.r.o. and contributors
- OkHttp and Okio, copyright Square, Inc.
- Guava's ListenableFuture, copyright The Guava Authors, and JSpecify, copyright The JSpecify Authors

OkHttp brings Mozilla's [Public Suffix List](https://publicsuffix.org/list/) along, unchanged, under the
[Mozilla Public License 2.0](https://www.mozilla.org/MPL/2.0/).

The iPhone and the Mac app use nothing but Apple's frameworks.

## Not included

Swipe typing was measured on FUTO's public swipe recordings (`futo-org/swipe.futo.org` on Hugging Face, MIT). They
aren't part of either app.
