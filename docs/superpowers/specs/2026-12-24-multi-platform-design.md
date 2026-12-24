# MicDrop on iPhone, Android and later desktop: design

Date: 2026-12-24
Status: approved 2026-12-24

## Intent

MicDrop is now open source, and people with Android phones should be able to use it too. One repository holds both
apps, every change is built and tested for both, and Android users download a ready APK from GitHub Releases. It is
public, so quality comes before speed: nothing is released that hasn't passed the checks.

MicDrop is one product with several apps. A feature is described once, in shared rules, and every app follows them. When
a person or a coding agent is asked to change a feature, those rules lead them to change it everywhere. A desktop app
is planned for later, so the structure has to fit a third app without being rebuilt.

## Goals

- An Android keyboard with what the iPhone one has: dictation with the three cleanup levels, raw mode and re-styling,
  "in Nepali" / "in Hindi", Fix with Undo, swipe typing, suggestions, learned words, emoji with search, History,
  light and dark.
- Both apps look, read and behave the same: same colours, sizes, layouts and texts, same word for the same swipe, same
  prompt for the same speech.
- A change to look, texts or logic in only one app fails the checks, unless it is written down with a reason.
- A desktop app can be added later by reusing what is shared, without moving anything again.
- One command builds and tests both on a Mac. GitHub checks what it can for every push and pull request.
- A version tag publishes a signed APK, but only if every check passes.
- The iPhone app keeps working, with its key, history and learned words untouched.

## Not goals

Building the desktop app now, Play Store, F-Droid, tablet layouts, on-device transcription,
autocorrect on space, and an iPhone download (Apple doesn't allow one without a paid account).

## It fails if it…

- …loses a dictation, or types into a different text box than the one it was started in.
- …leaks the OpenAI key to other apps, logs or backups.
- …learns, suggests, records or sends anything in a password field.
- …feels slower to type on than a normal keyboard.
- …lets the apps drift apart without anyone noticing.
- …publishes an APK that wasn't tested, or that existing users can't update to.

## Approaches

| | For | Against |
|---|---|---|
| **Native Kotlin (chosen)** | Android's standard tools, small app, easy to contribute to, no rewrite of the iPhone app. A Windows, Mac or Linux app can reuse the same Kotlin core | Logic exists twice, in Swift and Kotlin; shared rules and examples keep it equal |
| Swift core on Android | Logic written once | Official only since March 2026, bigger app, harder to debug, fewer contributors |
| Shared Kotlin core for both | Logic written once | Rewrites working iPhone code inside a tight memory limit |

## Repository

```
AGENTS.md         the working rules for people and coding agents (CLAUDE.md points to it)
apps/ios/         iPhone app and keyboard, from today's DictationKeyboard/
apps/android/     Android app and keyboard
                  apps/desktop/ comes later
core/swift/       logic for Apple apps: typing, prompts, OpenAI, history (today's Core/)
core/kotlin/      the same logic in plain Kotlin, with nothing from Android in it, so desktop can use it
shared/features/  one page per feature: what it does, its states, its rules
shared/design/    colours, sizes, spacing, animation timings, key layouts, all texts
shared/data/      word list, prompts, emoji, common words, letter counts
shared/examples/  inputs and expected results that both cores must pass
shared/generate   turns design/ and data/ into Swift and Kotlin
tools/            scripts for word lists, swipe tests, prompts and pictures
build.sh          builds and tests everything; --ios or --android for one
VERSION           the version number all apps use
.github/          checks and releases
```

Generated files are committed, so opening either project needs no extra step.

## Staying the same

**1. One place for each thing.** Nothing in `shared/` is repeated by hand in an app:

| What | Where it is decided | How the apps get it |
|---|---|---|
| What a feature does | `shared/features/dictation.md` and so on | People and agents follow it |
| Colours, sizes, timings, key layouts, texts | `shared/design/` | Generated code |
| Prompts, words, emoji | `shared/data/` | Generated code, or the same file |
| Results of the logic | `shared/examples/` | Both cores run them as tests |

Today the iPhone's colours are in one file, but about 60 sizes and 140 texts are spread through its screens. They move
to `shared/design/` without changing what the user sees.

**2. The rules for changing a feature,** in `AGENTS.md`, which coding agents read first:

1. Read the feature's page in `shared/features/`. Change the page first.
2. Change shared design, data or examples, and run `shared/generate`.
3. Change **every** app. Never leave one for later without recording it in the feature table.
4. Run `build.sh`, and compare the apps' pictures side by side.
5. Finish only when the checks pass on every app.

**3. A feature table that is checked.** `shared/features/features.json` lists each feature and, for each app, one of:
*done* (naming the test that proves it), *missing* (with a GitHub issue), or *different on purpose* (with the reason).
Adding desktop adds a column. The README's table is generated from it.

**4. Checks that catch drift:**
- Generated code is out of date, or a feature has no entry for an app.
- A test named in the table doesn't exist or didn't pass.
- An app uses a colour or text that isn't from `shared/design/`.
- The result for a shared example differs.
- A screen looks different from its approved picture. Both apps draw the same named screens with the same example
  content. The pictures are also put side by side, for a person or agent to compare, because fonts and system parts are
  never identical to the pixel.

No check can judge whether two behaviours feel the same. The feature pages and side-by-side pictures are for that.

**Allowed differences.** What belongs to the platform stays native: system font, emoji drawings, back gesture, vibration,
switches and permission screens. The ones known now are the globe key (iPhone only) and suggestions (below).

**Recorded swipes.** Before the first release, the whole recorded set (about 82,000, too big for the repository) runs
through both cores. Every difference is explained or fixed.

**Desktop later.** It would reuse `core/kotlin` on any computer, or `core/swift` on a Mac, plus everything in `shared/`.
It won't be a keyboard, more likely a shortcut that dictates into the current app, so typing features would be marked
*different on purpose*. It gets its own design when its time comes. Until then, `core/kotlin` is also tested on a Mac,
to keep it free of Android.

## The Android app

- **App ID** `com.bivav.micdrop`. It can never change after the first release. **Android 10 (API 29) or newer.**
- **Keyboard:** an `InputMethodService`. The keys are one custom-drawn view, for speed. Setup, History and Settings use
  Jetpack Compose.
- **Look:** from `shared/design/`: the same layout, black-and-white theme, wave and star as on the iPhone.
- **Recording:** inside the keyboard, straight to a file. Ogg/Opus is the first choice, because a
  recording cut short stays usable; stage 1 confirms that OpenAI's accepted formats and Android 10 both allow it. (Some
  Android 10 systems turned out to have no Opus encoder. There it records WAV, which also stays usable.) The app's
  setup screen asks for the microphone. Recording stops when the keyboard closes, and what was said is kept.
- **Suggestions:** the iPhone uses Apple's spell checker, which Android lacks. Here completions and typo fixes come from
  the 50,000-word list plus learned words, so results can differ. If that proves as good as Apple's, the iPhone switches to
  it too and the difference goes away.
- **Text box:** a dictation is inserted only into the box it started in. Otherwise it goes to History.
- **Password fields:** plain typing only. No mic, Fix, swipe, suggestions or learning. Apps that ask keyboards not to
  learn (private browsing) are respected.

### Safety

- The OpenAI key is encrypted with a key held in Android's Keystore, which can't be read out of the phone. It is only
  entered in the app, on a screen that blocks screenshots.
- Nothing is included in Google backups or phone-to-phone transfer: not the key, History or learned words.
- Permissions: internet and microphone. No contacts, storage, analytics or crash reporting. If stage 1 shows
  that a microphone service is needed, that permission and its notification are added.
- Only OpenAI is contacted, over HTTPS. Text and keys are never logged.
- Few dependencies: AndroidX, coroutines, OkHttp, serialization. Versions are locked.

## Checks on GitHub

Every push and pull request:

| Check | Runs on |
|---|---|
| Parity: generated code, feature table, colours and texts | Linux |
| Kotlin core and shared examples, Android Lint with no warnings allowed, APK build, Android pictures | Linux |
| Keyboard tests on an emulator with Android 10, the oldest supported version | Linux |

Only `./build.sh` on a Mac checks the iPhone app and the keyboard on Android 16. GitHub rarely had a free Mac, and its
Android 16 emulator was too slow for tests that touch the screen.

The emulator tests type, swipe, dictate against a fake OpenAI server, use Fix and Undo, rotate, switch boxes
mid-dictation, and open a password field. No check uses a real OpenAI key or costs money.

Actions are pinned to exact versions, get read-only access, and never see the signing key on pull requests.

## Releases

1. Change `VERSION`, and push a tag such as `v0.2.0`.
2. All checks run again. If one fails, nothing is published.
3. GitHub signs the APK and publishes it with its SHA-256 and proof of which commit it was built from.

**Signing key:** made once, on the maintainer's Mac. One copy goes in GitHub's encrypted secrets, limited to release
tags, and one in the maintainer's password manager. If it is lost, nobody can update without uninstalling. It is made
only after the maintainer says so.

**Beta first:** releases are marked as a pre-release until the app has been used on a real phone.

**Google's rules:** direct APK installs need no registration today. Wider rules are due in 2027; registering ($25 and
ID) is the maintainer's decision then. The README tells people what to expect.

## Stages

Each stage ends with its tests passing, before the next starts. Work happens on a branch, so `master` always works.

1. **Prove the mic.** A throwaway keyboard that records on Android 10 and 16. If a keyboard can't record without
   leaving the app, stop and decide again.
2. **Reorganise.** Move folders in a commit that does nothing else. Then add the iPhone checks and pictures, so the next
   steps can prove nothing changed. Reinstall the Mac renewal job, which points at the old folder.
3. **Shared rules.** Write the feature pages from what the iPhone does today. Move colours, sizes, texts, prompts and
   examples to `shared/`. Add `AGENTS.md`, the feature table and the parity checks. The iPhone pictures must not change.
4. **Kotlin core,** passing every shared example and the recorded-swipe comparison.
5. **Android typing:** keys, swipe, suggestions, emoji.
6. **Android voice:** dictation, re-styling, Fix, History, setup, settings.
7. **Release:** emulator tests on GitHub, signing, README with Android pictures, contributor guide, first beta.

**Test of the rules:** before the first release, a small change is made to one feature by following only `AGENTS.md`, and
once deliberately in one app only. The first must reach both apps, and the checks must stop the second.

## Known risks

| Risk | What we do |
|---|---|
| Google doesn't document mic use by keyboards | Stage 1, before anything else is built |
| Phone makers change keyboard behaviour (Samsung, Xiaomi) | Beta label, and a bug form that asks for phone and version |
| The apps drift apart | Shared rules, feature table and parity checks on every change |
| Moving sizes and texts out of the iPhone app breaks something | Pictures of every screen before and after must match |
| Moving folders breaks people's clones or the renewal job | One commit that only moves files; README updated with it |

## Downloads this needs on the Mac

| What | From | Size |
|---|---|---|
| Gradle 9.9.4 | services.gradle.org | 129 MB |
| Android 17 platform (37.0) | dl.google.com, Google's SDK tool | 64 MB |
| Android 10 emulator image, for the oldest supported version | same | 475 MB |
| Build tools, if the newer Android plugin asks for them | same | about 60 MB |
| Libraries: Android plugin, Kotlin, AndroidX, OkHttp, test tools | Google Maven, Maven Central | several hundred MB (estimate) |

The Android 16 emulator image is already installed.
