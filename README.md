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
    <th colspan="2">iPhone</th>
    <th colspan="2">Android</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/iphone/keyboard.png" width="180" alt="MicDrop's keyboard with word suggestions, Fix and the mic, on iPhone"><br>The keyboard</td>
    <td align="center"><img src="docs/images/iphone/done.png" width="180" alt="The finished message in the chat, with buttons for other styles, on iPhone"><br>Say it, and it's typed</td>
    <td align="center"><img src="docs/images/android/keyboard.png" width="180" alt="MicDrop's keyboard with word suggestions, Fix and the mic, on Android"><br>The keyboard</td>
    <td align="center"><img src="docs/images/android/done.png" width="180" alt="The finished message in the chat, with buttons for other styles, on Android"><br>Say it, and it's typed</td>
  </tr>
</table>

## Made for Nepali too

Speak Nepali the way you talk to friends, English words and all. It types it the way you'd text it.

You say: *"timi k gardai, aaja dinner jaane ho"*

<table>
  <tr>
    <th colspan="2">iPhone</th>
    <th colspan="2">Android</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/iphone/nepali-english-letters.png" width="180" alt="The message typed in Nepali with English letters, on iPhone"><br>In English letters,<br>the way you text</td>
    <td align="center"><img src="docs/images/iphone/nepali-devanagari.png" width="180" alt="The same message typed in Devanagari, with dinner left in English, on iPhone"><br>End with <i>"in Nepali"</i><br>for Devanagari</td>
    <td align="center"><img src="docs/images/android/nepali-english-letters.png" width="180" alt="The message typed in Nepali with English letters, on Android"><br>In English letters,<br>the way you text</td>
    <td align="center"><img src="docs/images/android/nepali-devanagari.png" width="180" alt="The same message typed in Devanagari, with dinner left in English, on Android"><br>End with <i>"in Nepali"</i><br>for Devanagari</td>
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

   <img src="docs/images/android/setup.png" width="200" alt="The Setup list with everything ticked, on Android">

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

   <img src="docs/images/iphone/setup.png" width="200" alt="The Setup list with everything ticked, on iPhone">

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
    <th>iPhone</th>
    <td align="center"><img src="docs/images/iphone/listening.png" width="200" alt="The voice screen while listening: a moving wave, a cross and a tick, on iPhone"><br>1. Tap the mic, wait<br>for 2 · 1, and talk</td>
    <td align="center"><img src="docs/images/iphone/writing.png" width="200" alt="The voice screen while it writes the message, on iPhone"><br>2. Tap ✓ and<br>it writes</td>
    <td align="center"><img src="docs/images/iphone/done.png" width="200" alt="The finished message in the chat, with buttons for other styles, on iPhone"><br>3. Send it, or tap<br>another style</td>
  </tr>
  <tr>
    <th>Android</th>
    <td align="center"><img src="docs/images/android/listening.png" width="200" alt="The voice screen while listening: a moving wave, a cross and a tick, on Android"><br>1. Tap the mic, wait<br>for 2 · 1, and talk</td>
    <td align="center"><img src="docs/images/android/writing.png" width="200" alt="The voice screen while it writes the message, on Android"><br>2. Tap ✓ and<br>it writes</td>
    <td align="center"><img src="docs/images/android/done.png" width="200" alt="The finished message in the chat, with buttons for other styles, on Android"><br>3. Send it, or tap<br>another style</td>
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
    <th colspan="2">iPhone</th>
    <th colspan="2">Android</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/iphone/swipe.png" width="180" alt="A finger's trail from S to O to N, with soon as the first guess, on iPhone"><br>Swipe a word</td>
    <td align="center"><img src="docs/images/iphone/emoji.png" width="180" alt="The emoji panel with its categories, on iPhone"><br>Emoji</td>
    <td align="center"><img src="docs/images/android/swipe.png" width="180" alt="A finger's trail from S to O to N, with soon as the first guess, on Android"><br>Swipe a word</td>
    <td align="center"><img src="docs/images/android/emoji.png" width="180" alt="The emoji panel with its categories, on Android"><br>Emoji</td>
  </tr>
</table>

- **Swipe:** slide across the letters of a word and lift. If it guessed wrong, tap another word above the keys, or
  press ⌫ once to take the whole word back. For a double letter, as in "too", pause on it briefly.
- **Fix** corrects the whole message, however you wrote it.
- **Emoji:** tap ☺ beside 123, then 🔍 to search. Hold an emoji to change its skin tone.

<table>
  <tr>
    <th colspan="2">iPhone</th>
    <th colspan="2">Android</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/iphone/fix-before.png" width="180" alt="A message with two typos and the Fix button, on iPhone"><br>Tap Fix…</td>
    <td align="center"><img src="docs/images/iphone/fix-after.png" width="180" alt="The same message corrected, with Undo in place of Fix, on iPhone"><br>…and Undo if you<br>don't like it</td>
    <td align="center"><img src="docs/images/android/fix-before.png" width="180" alt="A message with two typos and the Fix button, on Android"><br>Tap Fix…</td>
    <td align="center"><img src="docs/images/android/fix-after.png" width="180" alt="The same message corrected, with Undo in place of Fix, on Android"><br>…and Undo if you<br>don't like it</td>
  </tr>
</table>

### History and settings

<table>
  <tr>
    <th colspan="2">iPhone</th>
    <th colspan="2">Android</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/iphone/history.png" width="180" alt="History: a list of earlier dictations, on iPhone"><br>History</td>
    <td align="center"><img src="docs/images/iphone/settings.png" width="180" alt="Settings: cleanup level, recording length, swipe typing and learned words, on iPhone"><br>Settings</td>
    <td align="center"><img src="docs/images/android/history.png" width="180" alt="History: a list of earlier dictations, on Android"><br>History</td>
    <td align="center"><img src="docs/images/android/settings.png" width="180" alt="Settings: cleanup level, recording length, swipe typing and learned words, on Android"><br>Settings</td>
  </tr>
</table>

### Light mode

MicDrop follows your phone's light or dark setting.

<table>
  <tr>
    <th>iPhone</th>
    <th>Android</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/iphone/light.png" width="200" alt="The same keyboard in light mode, on iPhone"><br>Light</td>
    <td align="center"><img src="docs/images/android/light.png" width="200" alt="The same keyboard in light mode, on Android"><br>Light</td>
  </tr>
</table>

<sub>The pictures come from the iPhone simulator and the Android emulator, with example messages and results. The iPhone ones
were taken on iOS 18, so tabs and switches in the app can look a little different on yours.</sub>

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
