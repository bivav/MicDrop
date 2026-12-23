# MicDrop

*Say it, drop the mic, and it's typed.*

An iPhone keyboard with a mic. Ramble into it, and it types a clean message in whatever app you're in, without
leaving that app.

- **Dictation:** drops the "um"s, false starts and corrections ("Tuesday, no, Wednesday"), and keeps your tone. Three
  cleanup levels. Say "in Nepali" or "in Hindi" at the end to get that script.
- **Fix:** corrects the typos in the whole message, with Undo.
- **Typing:** swipe typing, word suggestions, emoji with search, light and dark.
- **Learns on the phone:** words you type and dictate, including Nepali and Hindi written in English letters.

There is no server. The app talks straight to OpenAI with your own API key.

## Before you start

- You need a Mac with Xcode 26 or later, an iPhone on iOS 26 or later, and an
  [OpenAI API key](https://platform.openai.com/api-keys). **You pay OpenAI for what you use**, so set a monthly
  spend limit on the key.
- It isn't on the App Store: you build it yourself. A free Apple account works, but iOS stops opening the app
  after 7 days until you install it again (see "Keep it running").
- iOS doesn't let keyboards use the microphone directly. MicDrop records through a hidden web view inside the
  keyboard. Apple doesn't document this, so an iOS update could break it.

## Install

1. Get the code and make your own settings file:

   ```bash
   git clone https://github.com/bivav/MicDrop.git
   cd MicDrop/DictationKeyboard
   cp Local.xcconfig.example Local.xcconfig
   ```

2. Fill in `Local.xcconfig`:
   - `MICDROP_ID`: any ID nobody else uses, such as `com.yourname.micdrop`. Building fails if you skip this,
     because Apple ties each ID to one account.
   - `DEVELOPMENT_TEAM`: your 10-character Team ID. Add your Apple account in Xcode under Settings > Accounts. If you
     have a paid account, the ID is on [your membership page](https://developer.apple.com/account). With a free
     one, open Keychain Access, double-click your "Apple Development" certificate, and copy "Organizational Unit".
3. Open `MicDrop.xcodeproj`, connect your iPhone, choose it at the top, and press Run. On a first install, iOS asks you
   to turn on Developer Mode and to trust your account (Settings > General > VPN & Device Management).
4. Open MicDrop on the phone and follow its Setup list: add the keyboard, allow Full Access and the microphone, and
   enter your OpenAI key.

### Keep it running on a free account

`Tools/renew` is an optional Mac job that rebuilds and reinstalls the app over Wi-Fi before the 7 days are up. From
`DictationKeyboard`, with your phone's identifier from `xcrun devicectl list devices`:

```bash
Tools/renew/install.sh <device UDID>
```

`Tools/renew/install.sh --off` removes it. It builds the last commit on `master`.

## Privacy

- **Sent to OpenAI:** the audio you dictate and its text, and the message when you tap Fix. What you
  type or swipe is not sent. When the keyboard opens, it makes an empty request to OpenAI (no key, no text) so that
  dictation starts faster.
- **Your key** is stored in the iPhone's Keychain, readable only by MicDrop and its keyboard, and
  can't be moved to another device.
- **Learned words and History** are kept on the phone, and are part of its normal iPhone backups.
- "Full Access" is needed for the network and the shared Keychain. The code is here, so you can check what it does.

## For developers

- `Core/`: logic without UI. Run its tests from `DictationKeyboard` with `swift test --package-path Core`.
- `Keyboard/` is the keyboard, and `App/` is the app with setup, history and settings.
- `project.yml` is the source of `MicDrop.xcodeproj`. After adding or moving files, run `xcodegen generate` and commit
  both.
- Design notes are in `docs/`.

## Licence

[MIT](LICENSE). The swipe word list comes from Android's keyboard under Apache 2.0: see
[THIRD-PARTY.md](THIRD-PARTY.md).
