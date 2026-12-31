# Contributing

Thank you for helping. MicDrop has an app for each phone, and they stay the same: a change to a feature is made in both, in one
pull request. The Mac app is optional, and goes its own way where a Mac is different.
[AGENTS.md](AGENTS.md) has the short rules, for people and for coding agents.

## Set up

- **All apps:** a Mac with Xcode 26 or later, a JDK 17, and the Android SDK (Android Studio installs it). The
  scripts find both in their usual places on a Mac. Elsewhere, set `JAVA_HOME` and `ANDROID_HOME`.
- **The Mac app:** macOS 26. [apps/mac/README.md](apps/mac/README.md) has more.
- **Android only:** Linux works too. GitHub doesn't check the iPhone app, so say in the pull request that you couldn't.
- Python 3.11 or later and zsh, which a Mac has. No Python packages are needed.

## Check your change

```bash
./build.sh
```

It checks that the apps are the same, runs every test, and builds them. `--ios`, `--android` or `--mac` does one. With an
Android emulator running it also tries the real keyboard there. GitHub checks only Android, and the keyboard only on Android
15, so run this on a Mac with an Android 16 emulator before pushing. No test needs an OpenAI key or costs money.

If a screen changed on purpose, look at the new pictures with `tools/pictures/side-by-side.py`, then approve them with
`tools/pictures/check.sh ios --approve` and `android --approve`.

## If you can only do one phone

A feature is merged once it is on the iPhone and on Android. Open a draft pull request with the phone you can do, and say that
you need help with the other one. It is added to the same pull request. The checks fail until then, and that's expected.

The Mac app is optional: say `missing` and why in `shared/features/features.json`.

## Pull requests

- One change each, with a test that fails without it.
- Never put a real OpenAI key, or somebody's real messages, in a test, picture or issue.
- New libraries, permissions and servers need a good reason. Ask in an issue first. After changing a library, record its
  checksums from `apps/android`: `./gradlew --write-verification-metadata sha256 :core:test :app:testDebugUnitTest
  :app:lintDebug :app:assembleDebug :app:assembleDebugAndroidTest :app:assembleRelease`. The `aapt2` file for Linux has
  to be added by hand on a Mac, and the one for Macs on Linux.

Something that puts keys or messages at risk? Please report it privately, under Security > Report a vulnerability.
