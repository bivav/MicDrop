# MicDrop

*Say it, drop the mic, and it's typed.*

A keyboard with a mic, for iPhone and Android. Ramble into it, and it types a clean message in whatever app you're in, without
leaving that app. Made for people who text in **English, Nepali**, or both in the same sentence.

- **Dictation:** drops the "um"s, false starts and corrections ("Tuesday, no, Wednesday"), and keeps your tone. Three
  cleanup levels. Say "in Nepali" or "in Hindi" at the end to get that script.
- **Fix:** corrects the typos in the whole message, with Undo.
- **Typing:** swipe typing, word suggestions, emoji with search, light and dark.
- **Learns on the phone:** words you type and dictate, including Nepali and Hindi written in English letters.

There is no server. The app talks straight to OpenAI with your own API key.

<table>
  <tr>
    <td align="center"><img src="docs/images/keyboard-dark.png" width="230" alt="MicDrop's keyboard in dark mode, with Fix and the mic above the keys"><br>The keyboard</td>
    <td align="center"><img src="docs/images/listening.png" width="230" alt="The voice screen while listening: a moving wave, a cross and a tick"><br>Say it</td>
    <td align="center"><img src="docs/images/done.png" width="230" alt="The finished message in the chat, with buttons for other styles"><br>It's typed</td>
  </tr>
</table>

## Made for Nepali too

Speak Nepali the way you talk to friends, English words and all. It types it the way you'd text it.

<table>
  <tr>
    <td align="center"><img src="docs/images/nepali-listening.png" width="230" alt="The voice screen listening, over a chat in Nepali"><br>You say: <i>"timi k gardai, aaja<br>dinner jaane ho"</i></td>
    <td align="center"><img src="docs/images/nepali-english-letters.png" width="230" alt="The message typed in Nepali with English letters"><br>It types English letters,<br>the way you text</td>
    <td align="center"><img src="docs/images/nepali-devanagari.png" width="230" alt="The same message typed in Devanagari, with dinner left in English"><br>End with <i>"in Nepali"</i><br>for Devanagari</td>
  </tr>
</table>

- **It stays Nepali.** Nothing is translated to English, and English words you mix in stay in English.
- **Ta, timi and tapai stay as you said them.** It never makes you more or less polite.
- **Fix leaves Nepali alone.** "K cha" and "kata" aren't treated as typos.
- **Swiping learns your Nepali.** Once you've typed or dictated a word twice, you can swipe it, in your own spelling.
  It looks at the words before it to tell Nepali from English ("kina" or "kinda").
- **Only spoke English?** End with "in Nepali" and it's translated into casual Nepali.

Hindi works the same way: end with "in Hindi" for Devanagari.

## Before you start

You need an [OpenAI API key](https://platform.openai.com/api-keys). **You pay OpenAI for what you use**, so set a monthly
spend limit on the key.

| | iPhone | Android |
|---|---|---|
| Phone | iOS 26 or later | Android 10 or later |
| How you get it | Build it on a Mac | Build it on a Mac or Linux. A download comes with the first release |
| State | In daily use | New: tested on emulators, not yet on a real phone |

## Install on Android

1. Get the code. You need a JDK 17 and the Android SDK, which [Android Studio](https://developer.android.com/studio)
   installs. Then connect your phone with USB debugging turned on:

   ```bash
   git clone https://github.com/bivav/MicDrop.git
   cd MicDrop/apps/android
   export ANDROID_HOME=~/Library/Android/sdk   # on Linux: ~/Android/Sdk
   ./gradlew installDebug
   ```

2. Open MicDrop and follow its Setup list: turn the keyboard on, switch to it, allow the microphone, and enter your OpenAI
   key.

   <img src="docs/images/setup-android.png" width="230" alt="The Setup list on Android: add keyboard, switch to MicDrop, allow microphone, add OpenAI key">

Android warns that a keyboard can read what you type. It says so about every keyboard that didn't come with the phone. See
[Privacy](#privacy) for what MicDrop does with it.

## Install on iPhone

- You need a Mac with Xcode 26 or later. A free Apple account works, but iOS stops opening the app after 7 days until you
  install it again (see "Keep it running").
- iOS doesn't let keyboards use the microphone directly. MicDrop records through a hidden web view inside the
  keyboard. Apple doesn't document this, so an iOS update could break it.

1. Get the code and make your own settings file:

   ```bash
   git clone https://github.com/bivav/MicDrop.git
   cd MicDrop/apps/ios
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

   <img src="docs/images/setup.png" width="230" alt="The Setup list: add keyboard, allow Full Access, allow microphone, add OpenAI key">

### Keep it running on a free account

`tools/renew` is an optional Mac job that rebuilds and reinstalls the app over Wi-Fi before the 7 days are up. From
`apps/ios`, with your phone's identifier from `xcrun devicectl list devices`:

```bash
tools/renew/install.sh <device UDID>
```

`tools/renew/install.sh --off` removes it. It builds the last commit on `master`. While the Mac is locked it waits, and a Mac
notification tells you if Xcode needs you to sign in to your Apple account again. `tools/renew/test.sh` tests the job.

## How to use it

Choose MicDrop in any app: hold 🌐 on an iPhone, or tap the keyboard symbol at the bottom on Android.

### Talk instead of typing

<table>
  <tr>
    <td align="center"><img src="docs/images/listening.png" width="230" alt="Listening"><br>1. Tap the mic, wait for 2 · 1, and talk</td>
    <td align="center"><img src="docs/images/writing.png" width="230" alt="Writing"><br>2. Tap ✓ and it writes</td>
    <td align="center"><img src="docs/images/done.png" width="230" alt="Done"><br>3. Send it, or tap another style</td>
  </tr>
</table>

For example, you say: *"um yeah so lets do tuesday no wait wednesday at like six cause im stuck at work till five"*<br>
It types: **"Yeah! Let's do Wednesday at 6, I'm stuck at work till 5."**

- **✕** drops the recording. Nothing is typed.
- **Light, Balanced, Polished** set how much it tidies up. Tap the ✦ button to switch, or tap a style afterwards to
  rewrite what you just said. **Raw** is your words as they were heard.
- **Hold the mic** to skip the cleanup altogether.
- **Finish with "in Nepali" or "in Hindi"** to get the message in that script. Without it, both are written in English
  letters. If your sentence is about the language itself, pause before you say it.
- **Lost something?** Every dictation is in the app under History, where you can copy it or retry one that failed.

### Swipe, fix and emoji

<table>
  <tr>
    <td align="center"><img src="docs/images/swipe.png" width="230" alt="A finger's trail from S to O to N, with soon as the first guess"><br>Swipe a word</td>
    <td align="center"><img src="docs/images/fix-before.png" width="230" alt="A message with two typos and the Fix button"><br>Tap Fix…</td>
    <td align="center"><img src="docs/images/fix-after.png" width="230" alt="The same message corrected, with Undo in place of Fix"><br>…and Undo if you don't like it</td>
  </tr>
</table>

- **Swipe:** slide across the letters of a word and lift. If it guessed wrong, tap another word above the keys, or
  press ⌫ once to take the whole word back. For a double letter, as in "too", pause on it briefly.
- **Fix** corrects the whole message, however you wrote it.
- **Emoji:** tap ☺ beside 123, then 🔍 to search. Hold an emoji to change its skin tone.

<table>
  <tr>
    <td align="center"><img src="docs/images/emoji.png" width="230" alt="The emoji panel in dark mode, with recents and categories"><br>Emoji</td>
    <td align="center"><img src="docs/images/settings.png" width="230" alt="Settings: cleanup level, recording length, swipe typing and learned words"><br>Settings</td>
  </tr>
</table>

And on Android:

<table>
  <tr>
    <td align="center"><img src="docs/images/android-keyboard.png" width="280" alt="MicDrop's keyboard on Android, with suggestions, Fix and the mic"><br>The keyboard</td>
    <td align="center"><img src="docs/images/android-listening.png" width="280" alt="The voice screen on Android: the same wave, cross and tick"><br>Listening</td>
  </tr>
</table>

<sub>Most pictures were taken in the iPhone simulator, with example messages and results. Android looks nearly the same.</sub>

## What each phone does

<!-- features -->
| Feature | iPhone | Android |
|---|---|---|
| [Dictation](shared/features/dictation.md) | ✓ | ✓ |
| [Other styles](shared/features/restyle.md) | ✓ | ✓ |
| [Fix](shared/features/fix.md) | ✓ | ✓ |
| [Typing](shared/features/typing.md) | ✓<sup>1</sup> | ✓ |
| [Swipe typing](shared/features/swipe.md) | ✓ | ✓ |
| [Suggestions](shared/features/suggestions.md) | ✓ | ✓<sup>2</sup> |
| [Learned words](shared/features/learned-words.md) | ✓ | ✓ |
| [Emoji](shared/features/emoji.md) | ✓ | ✓ |
| [History](shared/features/history.md) | ✓<sup>3</sup> | ✓ |
| [Setup](shared/features/setup.md) | ✓ | ✓<sup>4</sup> |
| [Settings](shared/features/settings.md) | ✓ | ✓ |
| [The OpenAI key](shared/features/key-storage.md) | ✓ | ✓ |

1. **iPhone, Typing: boxes for passwords.** iPhone shows its own keyboard for passwords.
2. **Android, Suggestions: where they come from.** Android has no spell checker like the iPhone's: the 50,000 words for swiping finish and correct words instead.
3. **iPhone, History: backups.** History and learned words are part of the iPhone's own backups.
4. **Android, Setup: checklist.** Android asks to turn the keyboard on and to choose it, and has no Full Access.
<!-- /features -->

## Privacy

- **Sent to OpenAI:** the audio you dictate and its text, and the message when you tap Fix. What you
  type or swipe is not sent. When the keyboard opens, it makes an empty request to OpenAI (no key, no text) so that
  dictation starts faster.
- **Your key** is stored encrypted, in the iPhone's Keychain or with a key from Android's Keystore. Only MicDrop can read
  it, and it can't be moved to another device.
- **Learned words and History** are kept on the phone. On an iPhone they are part of its normal backups; on Android they
  are left out of backups. History keeps the last 200 dictations for 30 days, and you can delete one or all of them in
  the app.
- **Passwords:** there is no mic, Fix, suggestions or learning there.
- **Permissions:** an iPhone needs "Full Access" for the network and the shared Keychain, and Android needs the internet
  and the microphone. The code is here, so you can check what it does.

## For developers

`./build.sh` checks, tests and builds both apps (`--ios` or `--android` for one).

- `shared/`: what both apps have in common: [features](shared/features/), design, texts, words and test examples.
- `core/swift/` and `core/kotlin/`: logic without UI. `apps/ios/` and `apps/android/`: the apps.
- [AGENTS.md](AGENTS.md) has the rules that keep the apps the same, and [CONTRIBUTING.md](CONTRIBUTING.md) how to help.
- Design notes are in `docs/`.

## Licence

[MIT](LICENSE). The swipe word list comes from Android's keyboard under Apache 2.0: see
[THIRD-PARTY.md](THIRD-PARTY.md).
