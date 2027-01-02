# MicDrop for Mac

What it does is in [shared/features/mac.md](../../shared/features/mac.md). This page is about working on it. It is a Swift
package without an Xcode project, on `core/swift`, and needs macOS 26.

## Build and test

| | |
|---|---|
| `./build.sh` | builds the app into `.build/apps`. `--install` also puts it in Applications |
| `./test.sh` | runs the tests against a pretend OpenAI |
| `./selftest.sh` | presses End and other shortcuts for real, against a pretend OpenAI. It takes the keyboard for about a minute, stops when another window comes in front, and also tries text boxes in a separate, empty Chrome |
| `./pictures.sh <folder>` | takes pictures of the card in every state, light and dark, with made-up texts. `mic`, `hop`, `note`, `words` or `clear` after the folder: Mochi, Mochi coming and going, and the words next to the pointer |
| `./try-speech.sh <folder>` | shows what sound files would become, with your real key |

`../../build.sh --mac` runs what doesn't need the keyboard. The app is signed with your Apple certificate if you have one.
Without one, macOS asks for Accessibility again after every build, and `./selftest.sh` can't press keys. `MICDROP_ID=com.yourname.micdrop.mac` builds it with an
ID of your own.

The last three build an app of their own (`./build.sh --testing`) and delete it when they are done. It has ways in that the app
people use doesn't have: any program could start it with a sound of its own, and spend money with the saved key.

## Good to know

- **Protected.** The app has the key, the microphone and Accessibility, so it is signed with the hardened runtime, also without a
  certificate: other programs can't load their code into it. `build.sh` stops when that is missing.
- **macOS 27.3.** It can allow MicDrop for some apps only, and then shows it no keys at all. `Access.swift` finds out which it is,
  and `HotKeys.swift` reserves the shortcut, which needs no permission. `./selftest.sh keys` shows what macOS lets it do, and
  `./selftest.sh chrome` tests it that way.
- **Asking other apps.** Which box has the cursor, and what is in it, comes from Accessibility. An app that hangs answers late, and
  every key press on the Mac passes our main thread, so `ScreenReader.swift` asks on a thread of its own. `Place.swift` decides
  what may be done with the words.
- **⌘ and a letter.** A key has another letter on other keyboards: the A of an American one is the Q of a French one.
  `KeyLayout.swift` finds the key in the layout in use.
- **The pointer.** macOS only lets the app in front change it, so the real one is hidden and Mochi is drawn in its place
  (`MochiPointer.swift`). Hiding it uses a call Apple doesn't document. Without it the arrow stays, with Mochi next to it.
- **The glass.** macOS draws the full depth of Liquid Glass only in the window with the keyboard, so `GlassPanel` says that it
  looks active, with names Apple doesn't document. Without them the card is only flatter.
- **Mochi** is drawn on the graphics chip from one shader (`Mochi.swift`), in under two milliseconds a picture.
- **Typing.** Text is pasted, and the clipboard is given back. While the shortcut is held, browsers and apps made like one get
  key presses, and other apps a few pasted words at a time, because macOS corrects what is typed there.
- **Listening by itself.** `BoxWatcher.swift` finds out which box has the cursor, and `AppController.keepUp` decides with every
  look what should listen: by how things are, never by one event, which could come at a bad moment. `SpeechEar.swift` asks
  the sound classifier of macOS ten times a second whether it hears speech or a whistle, `PauseFinder.swift` makes a beginning
  and a pause of that, and `BoxListener.swift` cuts the recording there. The next file listens before the last one stops, so no word is lost.
  How loud it is isn't enough to tell: through a real microphone a voice is as steady as a fan. `./selftest.sh mic` shows what
  yours tells. `Whistler.swift` waits for the whistle.
- **Typing while you talk.** `SoundTap` in `SpeechEar.swift` hands the sound on, from a moment before the voice was noticed.
  `Phrases.swift` cuts what is heard into pieces that can be written, and `BoxWriter.swift` writes them and puts the whole text in
  their place at the pause. It selects what it wrote through Accessibility and types over it, after `ScreenReader.holds` has
  found it there unchanged. Apps tell a little late where the cursor is, so it waits after every click and key.
- **Live words** come from OpenAI's `gpt-live-transcribe` (`LiveWords.swift`, and `LiveLine.swift` in `core/swift` for a box), over a WebSocket to `api.openai.com`. It
  writes Hindi and Nepali in Hindi letters, so `Hinglish.swift` and `Nepali.swift` in `core/swift` turn them into English ones by rules, at once. Orders use `gpt-6-luna`.
- **Files.** `~/Library/Application Support/MicDrop for Mac/` has the History, and `words.txt`: the names it should spell
  right, one on each line. The card shows and changes the same file (`NamesFile.swift`).
- **Its prompts** are in `MacPrompt.swift` and `Command.swift`, not in `shared/data/prompts`: those are for chat on a phone, and
  add emoji. Only what is said about the names is shared (`names.txt` there).
