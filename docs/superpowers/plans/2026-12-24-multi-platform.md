# MicDrop on iPhone and Android: implementation plan

> **For agentic workers:** use superpowers:executing-plans, task by task. Steps use checkboxes.

**Goal:** one repository in which the iPhone and Android apps follow the same shared rules, are checked on every push, and
ship as a signed APK.

**Architecture:** `shared/` holds the rules, design, data and examples. A generator turns design and data into Swift and
Kotlin. Two cores (`core/swift`, `core/kotlin`) hold the logic, and thin apps sit on top.

**Tech stack:** Swift 6 / SwiftUI / UIKit, iOS 26. Kotlin 2.5.0, Android Gradle plugin 9.5.3, Gradle 9.9.4, Compose BOM
2026.12.00, coroutines 1.11.0, OkHttp 5.5.1, serialization 1.13.0, JUnit. Python 3 standard library for the generator.

**Spec:** `docs/superpowers/specs/2026-12-24-multi-platform-design.md`

## Decided by the mic test (stage 1, done)

A keyboard records inside another app on Android 10 and 16 with only `RECORD_AUDIO`: `MediaRecorder`, source
`VOICE_RECOGNITION`, Ogg/Opus, 48 kHz mono, 32 kbit/s. `isClientSilenced` was false while the keyboard was open and true
within a second of closing it on Android 16. No foreground service. Emulators must run with `-no-audio` on a Mac,
because opening the Mac's microphone freezes them.

## Global constraints

- Android 10 (API 29) or newer, target API 36, compiled with 37. App ID `com.bivav.micdrop`.
- Permissions: `INTERNET`, `RECORD_AUDIO` only.
- `core/kotlin` has no Android dependency.
- The iPhone app's look, storage, app IDs and behaviour don't change. Its App Group and Keychain names stay as they are.
- Password fields: no mic, Fix, swipe, suggestions, or learning.
- Never log keys or text. Never store the key outside the Keychain or Keystore. Nothing in Android backups.
- No attribution lines in commits. No private details in anything committed. Push only when the owner says so.

## Review focus

1. The user switches text box or app while a dictation is being written: it must go to History, not the new box.
2. A phone call or another app takes the mic mid-dictation: keep what was recorded and say so.
3. An app whose text box reports nothing or lies about its cursor (web views, games): never delete text we can't see.
4. The keyboard is killed mid-recording: the recording is recovered on the next opening.
5. Emoji and other characters made of several code units next to the cursor: backspace removes the whole character. Swift
   counts characters and Kotlin counts UTF-16 units, so every length and offset in the port is suspect.

---

## Milestone A: reorganise and share

### Task 1: Move the folders

**Files:** `DictationKeyboard/{App,Keyboard,Config,project.yml,MicDrop.xcodeproj,ci_scripts,Local.xcconfig.example}` →
`apps/ios/`; `DictationKeyboard/Core` → `core/swift`; `Tools/renew` → `apps/ios/tools/renew`; other `Tools/*` → `tools/*`;
`Tools/swipe/SwipeWords.bin` → `shared/data/swipe-words.bin`.

- [ ] `git mv` everything, then fix only paths: `project.yml` (`../../core/swift`, `../../shared/data/swipe-words.bin`),
  tests that read `SwipeWords.bin`, tool scripts, `.gitignore`, README, THIRD-PARTY.
- [ ] `renew.sh` archives the whole of `master` and builds `apps/ios`. Its bundle resource name follows the new file.
- [ ] Verify: `swift test --package-path core/swift` gives 236 passing tests; `xcodegen generate` leaves no diff after
  commit; an unsigned simulator build succeeds; `git log --follow` works on a moved file.
- [ ] Commit: "Move the iPhone app and core to their new folders".

**When this lands on `master`** (owner's go-ahead): move the untracked `Local.xcconfig` to `apps/ios/`, run
`apps/ios/tools/renew/install.sh <device>` again, and force one renewal.

### Task 2: Pictures of every iPhone screen

**Files:** create `apps/ios/Pictures/` (unit-test target `MicDropPictures`, hosted by the app, compiling the keyboard's
sources), `shared/pictures/scenes.json`, `shared/pictures/ios/*.png`, `tools/pictures/compare.py`.

**Produces:** scene names both apps draw: `keys-light`, `keys-dark`, `keys-shift`, `symbols`, `symbols-more`,
`suggestions`, `fix-offered`, `fix-undo`, `restyle`, `voice-countdown`, `voice-listening`, `voice-writing`, `voice-done`,
`emoji-panel`, `emoji-search`, `emoji-search-empty`, `setup`, `history`, `history-empty`, `settings`, `key-entry`.

- [ ] Drawing is repeatable: animations are frozen at a given time, clocks and levels are fixed by the scene.
- [ ] `compare.py <approved> <new>` fails when more than 0.5% of pixels differ by more than 24/255 in any channel.
- [ ] Verify: two runs in a row pass; changing one colour fails.
- [ ] Commit.

### Task 3: Shared design and texts

**Files:** `shared/design/{tokens,layouts,strings}.json`; `shared/generate` (Python, no dependencies; `--check` exits 1 when
out of date); outputs `core/swift/Sources/DictationCore/Generated/*.swift` and
`core/kotlin/src/main/kotlin/com/bivav/micdrop/core/generated/*.kt`; test `tools/tests/test_generate.py`.

**Produces:**
- `tokens.json`: `color.<name> = {dark, light}` as `#RRGGBB` or `#RRGGBBAA`; `size.<name>`, `time.<name>` (ms). Swift
  `Design.Color.x: ThemeColor`, `Design.Size.x: CGFloat`, `Design.Time.x: Double` (seconds). Kotlin `Design.Color.X`,
  `Design.Size.x: Float`, `Design.Time.x: Long` (ms).
- `strings.json`: `"group.name": "text"`, or `{"ios": …, "android": …, "why": …}` where they must differ. `{n}`-style
  arguments become function parameters. `Strings.groupName` in both.
- `layouts.json`: rows of keys for the three pages, with widths. `KeyLayout.pages(...)` in both.

- [ ] Tests first for the generator: escaping of quotes, `$` in Kotlin and `\` in both; missing platform text fails;
  the order of output is stable.
- [ ] Replace literals in the iPhone app with generated names, one file at a time.
- [ ] Verify: Task 2's pictures are unchanged; 236 core tests pass.
- [ ] Commit per group: colours and sizes, texts, layouts.

### Task 4: Shared data and examples

**Files:** `shared/data/` (`prompts/*.json`, `emoji.json`, `emoji-keywords.json`, `common-words.txt`, `letter-pairs.json`,
`swipe-words.bin`); `shared/examples/*.json`; `core/swift/Tests/DictationCoreTests/SharedExamplesTests.swift`.

**Produces:** example files of the form `{"cases": [{"name", "in": {…}, "out": …}]}`: `language-command`, `typing-rules`,
`key-targeting`, `touch-rollover`, `typed-run`, `message-to-fix`, `typing-context`, `suggestions`, `learned-words`,
`own-words`, `swipe-detector`, `swipe`, `emoji-search`, `cleanup-prompt`, `proofread-prompt`, `openai-errors`, `openai-requests`,
`key-format`, `history`.

- [ ] Move the table-style cases of the existing Swift tests into these files. Tests that need Swift itself stay in Swift.
- [ ] Verify: the number of cases run is printed and isn't lower than before.
- [ ] Commit.

### Task 5: Feature pages, table, rules

**Files:** `AGENTS.md`; `CLAUDE.md` (one line, `@AGENTS.md`); `shared/features/*.md` (dictation, restyle, fix, typing, swipe,
suggestions, learned-words, emoji, history, setup, settings, key-storage); `shared/features/features.json`;
`tools/parity/check.py` with tests.

**Produces:** `features.json`: `{"dictation.start": {"page": "dictation.md", "ios": {"done": "<test id>"}, "android":
{"missing": "<issue or reason>"} | {"different": "<reason>"}}}`.

- [ ] Tests first for `check.py`: an app missing from an entry, an unknown test id, a page that doesn't exist, a hard-coded
  colour, a hard-coded text in an app folder, and stale generated files each fail with a message that says what to do.
- [ ] Commit.

### Task 6: One build command and GitHub checks for the iPhone

**Files:** `build.sh`, `VERSION`, `.github/workflows/checks.yml`.

- [ ] `./build.sh [--ios|--android]` runs parity, core tests, builds and pictures, and stops at the first failure.
- [ ] Workflow: `permissions: contents: read`, actions pinned to a commit, jobs `parity` (Linux) and `ios` (Mac).
- [ ] Commit.

## Milestone B: Kotlin core

One task per group. Each starts with the shared examples failing, ends with them passing, and is committed.

### Task 7: Project and text basics
`core/kotlin` Gradle module, wrapper with checksum, dependency lock and verification; the example runner; `TypingRules`,
`TypedRun`, `TypingContext`, `MessageToFix`, `LanguageCommand`, prompts, `ApiKeyFormat`.
Text is handled in user-visible characters through `Characters.kt` (`String.characters()`, `dropLastCharacter()`).

### Task 8: Touch
`KeyHitResolver`, `KeyTargeting`, `LetterModel`, `TouchRollover`, `SwipeDetector`. Own `Point` and `Rect` types.

### Task 9: Words
`SwipeWords` (reads `swipe-words.bin`), `SwipeDecoder`, `LearnedWords` and its store, `OwnWords`, `TypoDistance`,
`SuggestionRanker`, and new `WordCompleter`: completions by prefix and typo fixes within one edit (two for words of eight
letters or more) from the word list, replacing Apple's spell checker.
Verify also: `tools/swipe/compare` runs every recorded swipe through both cores and lists differences.

### Task 10: Emoji
`EmojiCatalog`, `EmojiSearch`, `EmojiHistory`. Emoji the phone can't draw are hidden by the app (`Paint.hasGlyph`).

### Task 11: OpenAI, History, pipeline
`OpenAIClient` (OkHttp; no logging; no redirects; same requests, time limits and errors), `HistoryStore` (same rules:
200 entries, 30 days, leases), `Settings`, `DictationPipeline`. Tested with a local web server.

## Milestone C: Android app

### Task 12: Keyboard shell and keys
`apps/android/app`: `MicDropService` (`InputMethodService`), `KeyGridView` (custom-drawn, multi-touch), `KeyboardController`
(the counterpart of `KeyboardModel`, plain Kotlin behind interfaces `TextBox`, `Recorder`, `Clock`, so it's tested without
Android). Shift, pages, autocapital, double space, backspace hold, return actions, key popups, vibration, light and dark.

### Task 13: Swipe and suggestions
Trail, swapping, taking back, suggestion bar, learning. Off in password, email, web address and no-learning boxes.

### Task 14: Emoji panel and search

### Task 15: Dictation
`AudioRecorder` (`MediaRecorder`, watches `isClientSilenced`), voice screen, countdown, cleanup, raw mode, re-styling,
recovery after being killed, Fix and Undo.

### Task 16: App
Compose: setup, key entry (`FLAG_SECURE`, `KeyVault` on Android Keystore AES-GCM), History, Settings.
`allowBackup=false` plus extraction rules that exclude everything.

### Task 17: Android pictures and emulator tests
The same scenes as Task 2 into `shared/pictures/android/`; `tools/pictures/side-by-side.py`. Emulator tests from the design,
on API 29 and 36.

## Milestone D: release

### Task 18: GitHub checks for Android, and the release workflow
Runs on tags `v*`; needs every check; signs from a protected environment; publishes APK, SHA-256 and build proof as a
pre-release. Tested with a throwaway key until the owner approves making the real one.

### Task 19: Documents
README for both phones with pictures, `CONTRIBUTING.md`, issue forms, licences of the Android libraries.

### Task 20: The rules' own test
Change one feature following only `AGENTS.md`: both apps change. Change one app only: the checks stop it.

## Needs the owner

Pushing, merging into `master`, making the signing key, and a try on a real Android phone.
