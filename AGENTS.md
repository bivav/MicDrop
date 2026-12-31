# Working on MicDrop

MicDrop is one product with an app for each phone (`apps/ios`, `apps/android`). They look, read and behave the same. What
they share is decided once, in `shared/`, and every app follows it.

The Mac app (`apps/mac`) isn't a keyboard, so it has a look and features of its own: `shared/features/mac.md`, with its
colours and texts in `shared/design/mac.json`. Where a phone's feature has no place on a Mac, `features.json` says why.

## Must

- **Every feature is on the iPhone and on Android, built in the same change.** Never finish one phone and leave the other for
  later. This goes for a new feature and for a change to one that is there. Only a fix for a fault the other phone doesn't
  have is made on one.
- `tools/parity/check.py` fails when `features.json` says `missing` for a phone. Don't get around it: `different` is only for
  what a phone can't do or already does itself, and needs the owner's yes.
- The Mac is optional. Without it, say `missing` and why.

## Changing a feature

1. Read the feature's page in `shared/features/`. Change the page first.
2. Change what is shared, then run `shared/generate`:
   - colours, sizes, timings, key layouts and every text: `shared/design/`
   - prompts, words and emoji: `shared/data/`
   - what the logic should answer: `shared/examples/`
3. Change **both phones**, and the Mac if it makes sense there. Name each one's tests or pictures in
   `shared/features/features.json`.
4. Run `./build.sh`, then `tools/pictures/side-by-side.py`, and compare the two phones.
5. It is finished when it works on both phones and the checks pass for every app.

## Where things are

| What | iPhone | Android |
|---|---|---|
| Logic without UI | `core/swift/` | `core/kotlin/` (nothing from Android in it) |
| Keyboard | `apps/ios/Keyboard/` | `apps/android/app/src/main/kotlin/com/bivav/micdrop/keyboard/` |
| Setup, History, Settings | `apps/ios/App/` | `apps/android/app/src/main/kotlin/com/bivav/micdrop/app/` |
| Pictures of its screens | `apps/ios/Pictures/` | `apps/android/app/src/androidTest/` (`PicturesTest`) |

After adding or moving Swift files, run `xcodegen generate` in `apps/ios`, and commit both.

## Always

- No colour, size or text is written in an app. The few exceptions end with `// not in shared/design: <why>`.
- Write a test that fails first, then the change.
- The OpenAI key is never logged, shown, stored unencrypted or sent anywhere but OpenAI. Tests use a made-up key and a
  pretend server, and never cost money.
- Never log, collect or send what the user types or says, except to OpenAI for what they asked.
- A dictation is never lost, and never typed into another box than the one it started in.
- New dependencies, permissions and hosts need the owner's yes.

## Adding an app

Add it to `apps` in `features.json`, and to the lists at the top of `tools/parity/check.py`. The checks then name every
feature it still needs. An app for Windows or Linux can use `core/kotlin`.
