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

There is also a [Mac app](#on-a-mac): press a key, talk, and it's typed in whatever app is in front.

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
    <td align="center"><img src="docs/images/iphone/listening.png" width="200" alt="The voice screen while listening: a moving wave, a cross and a tick, on iPhone"><br>1. Tap the mic and talk</td>
    <td align="center"><img src="docs/images/iphone/writing.png" width="200" alt="The voice screen while it writes the message, on iPhone"><br>2. Tap ✓ and<br>it writes</td>
    <td align="center"><img src="docs/images/iphone/done.png" width="200" alt="The finished message in the chat, with buttons for other styles, on iPhone"><br>3. Send it, or tap<br>another style</td>
  </tr>
  <tr>
    <th>Android</th>
    <td align="center"><img src="docs/images/android/listening.png" width="200" alt="The voice screen while listening: a moving wave, a cross and a tick, on Android"><br>1. Tap the mic and talk</td>
    <td align="center"><img src="docs/images/android/writing.png" width="200" alt="The voice screen while it writes the message, on Android"><br>2. Tap ✓ and<br>it writes</td>
    <td align="center"><img src="docs/images/android/done.png" width="200" alt="The finished message in the chat, with buttons for other styles, on Android"><br>3. Send it, or tap<br>another style</td>
  </tr>
</table>

For example, you say: *"um yeah so lets do tuesday no wait wednesday at like six cause im stuck at work till five"*<br>
It types: **"Yeah! Let's do Wednesday at 6, I'm stuck at work till 5."**

- **✕** drops the recording. Nothing is typed.
- **Light, Balanced, Polished** set how much it tidies up. Tap the ✦ button to switch, or tap a style afterwards to
  rewrite what you just said. **Raw** is your words as they were heard.
- **On iPhone there are three styles:** Raw, Shorten and Polish. The mic button itself listens, so the keys stay where they
  are. Raw keeps your words as you said them. A switch in Settings types them while you talk, which costs more. Tapped once
  more, Shorten makes it shorter still, and Polish writes another version.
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
- **Fix** corrects the whole message, however you wrote it. On iPhone that is the star beside the mic: it opens Raw, Shorten and
  Polish for what is already in the box. Undo and Redo are behind the three dots.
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

### Clipboard

Text you copy, ready to use again. It is off until you tap the clipboard button above the keys and turn it on. On
iPhone it is behind the three dots.

- **Tap** a text to type it. **Hold** it to edit it, delete it or make it a favourite.
- **Favourites** stay at the top until you remove them. The rest goes after 30 days, or when there are more than 100.
- It stays on your phone, and is never sent to OpenAI.
- **iPhone** only lets a keyboard look when it is open, so only the last thing you copied before that is kept. Set *Paste
  from Other Apps* to *Allow* in Settings > Apps > MicDrop, or it asks each time.
- **Android** keeps every copy while MicDrop is your keyboard, except what an app marks as secret.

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
still show the look before Liquid Glass.</sub>

## On a Mac

The Mac app isn't a keyboard. Tap **End** (fn → on a MacBook), talk, and tap it again: the message is typed where your
cursor is. While you talk, the pointer is Mochi, a small microphone that smiles with your voice. Then it drops.

<img src="docs/images/mac/mochi.png" width="720" alt="Mochi asleep, listening, with more lights in its handle as the voice gets louder, and dropped, on a Mac">

<img src="docs/images/mac/card.png" width="360" alt="The card with the settings, the shortcut and what was said, on a Mac">

- **Hold End** and the words are typed while you say them, just as you said them.
- **Start with "mic drop"** to change text: *"Mic drop, turn this into bullet points."* It works on what you selected, or on
  the whole box. ⌘Z brings the old text back.
- Everything is typed in English letters. **Always write in English** also translates it.
- **⌃⌘V** opens what you copied before, once you turn that on. What an app marks as secret isn't kept.

You need macOS 26, and Xcode 26 to build it:

```bash
git clone https://github.com/bivav/MicDrop.git
cd MicDrop
apps/mac/build.sh --install
open "/Applications/MicDrop for Mac.app"
```

A card under the mic in the menu bar asks for your OpenAI key and the microphone. From macOS 27.3 on, macOS asks about an app
the first time you talk in it. Until you allow it there, your words are copied instead of typed. You can also choose the apps
in **System Settings > Privacy & Security > System & App Protection Override**, with **Choose Apps**: MicDrop doesn't need the
override itself. An older macOS asks for Accessibility once, for all apps. Holding End costs about 1.7 US cents a minute.

## What each app does

<!-- features -->
| Feature | iPhone | Android | Mac |
|---|---|---|---|
| [Dictation](shared/features/dictation.md) | ✓<sup>1</sup> <sup>2</sup> | Partly<sup>3</sup> | ✓<sup>4</sup> <sup>5</sup> <sup>6</sup> <sup>7</sup> <sup>8</sup> <sup>9</sup> |
| [Other styles](shared/features/restyle.md) | ✓<sup>10</sup> <sup>11</sup> | Partly<sup>12</sup> | Different<sup>13</sup> |
| [Fix](shared/features/fix.md) | ✓<sup>14</sup> <sup>15</sup> | Partly<sup>16</sup> | ✓<sup>17</sup> <sup>18</sup> <sup>19</sup> |
| [Typing](shared/features/typing.md) | ✓<sup>20</sup> | Partly<sup>21</sup> | Different<sup>22</sup> |
| [Swipe typing](shared/features/swipe.md) | ✓ | ✓ | Different<sup>22</sup> |
| [Suggestions](shared/features/suggestions.md) | ✓ | ✓<sup>23</sup> | Different<sup>22</sup> |
| [Learned words](shared/features/learned-words.md) | ✓ | ✓ | Different<sup>22</sup> |
| [Emoji](shared/features/emoji.md) | ✓ | ✓ | Different<sup>22</sup> |
| [History](shared/features/history.md) | ✓<sup>24</sup> <sup>25</sup> | Partly<sup>26</sup> | ✓<sup>27</sup> <sup>28</sup> <sup>29</sup> |
| [Clipboard](shared/features/clipboard.md) | ✓<sup>30</sup> <sup>31</sup> <sup>32</sup> <sup>33</sup> | ✓ | ✓<sup>34</sup> <sup>35</sup> <sup>36</sup> <sup>37</sup> <sup>38</sup> |
| [Setup](shared/features/setup.md) | ✓ | Partly<sup>39</sup> <sup>40</sup> | ✓<sup>41</sup> <sup>42</sup> |
| [Settings](shared/features/settings.md) | ✓<sup>43</sup> | Partly<sup>44</sup> <sup>45</sup> | ✓<sup>46</sup> <sup>47</sup> <sup>48</sup> <sup>49</sup> <sup>50</sup> <sup>51</sup> |
| [The OpenAI key](shared/features/key-storage.md) | ✓ | ✓ | ✓<sup>52</sup> |
| [Only on a Mac](shared/features/mac.md) | Different<sup>53</sup> | Different<sup>54</sup> | ✓ |

1. **iPhone, Dictation: start and finish.** It listens in the mic button, and the keys stay. Then Mochi drops on them. A test on the iPhone first.
2. **iPhone, Dictation: levels.** Raw, Shorten and Polish, the same three everywhere.
3. **Android, Dictation: raw is typed while it is said.** Not yet: A test on the iPhone first.
4. **Mac, Dictation: start and finish.** A key starts and ends it, and the pointer shows that it listens. There is no voice screen, and a second tap always ends it.
5. **Mac, Dictation: raw.** Holding the key types the words while they are said.
6. **Mac, Dictation: levels.** Off, Light, Medium and Strong say how much is cut. There is no custom prompt.
7. **Mac, Dictation: language.** Always English letters: “in Nepali” at the end is typed as words. A switch translates everything into English.
8. **Mac, Dictation: never in the wrong place.** The words are copied too, not only kept in History. When an app doesn't say which box has the cursor, only the app is checked.
9. **Mac, Dictation: interruptions.** What was interrupted waits on the card for a click.
10. **iPhone, Other styles: offer.** ✕, Raw, Shorten and Polish, in the place of the star.
11. **iPhone, Other styles: change.** Raw, Shorten and Polish instead of the four styles. One more tap on the chosen one writes its next version.
12. **Android, Other styles: shorten and polish.** Not yet: A test on the iPhone first.
13. **Mac, Other styles.** Say it instead: “Mic drop, make this shorter.”
14. **iPhone, Fix: button.** A star, left of the mic. It opens the row of styles.
15. **iPhone, Fix: fix and undo.** It polishes: more than typos may change. Undo is behind the three dots.
16. **Android, Fix: polish.** Not yet: A test on the iPhone first.
17. **Mac, Fix: button.** Say “Mic drop, fix it”. ⌘Z brings the old text back.
18. **Mac, Fix: fix and undo.** Say “Mic drop, fix it”. ⌘Z brings the old text back.
19. **Mac, Fix: polish.** Say it instead: “Mic drop, make this sound better.”
20. **iPhone, Typing: boxes for passwords.** iPhone shows its own keyboard for passwords.
21. **Android, Typing: undo and redo.** Not yet: A test on the iPhone first.
22. **Mac, Typing, Swipe typing, Suggestions, Learned words, Emoji.** It isn't a keyboard.
23. **Android, Suggestions: where they come from.** Android has no spell checker like the iPhone's: the 50,000 words for swiping finish and correct words instead.
24. **iPhone, History: one dictation.** It opens in the list.
25. **iPhone, History: backups.** History and learned words are part of the iPhone's own backups.
26. **Android, History: turned off.** Not yet: A test on the iPhone first.
27. **Mac, History: list.** It can be searched and turned off, and doesn't show how long each one was.
28. **Mac, History: turned off.** The switch is with the list on the card.
29. **Mac, History: try again.** What was interrupted waits for a click.
30. **iPhone, Clipboard: panel.** Cards as high as their texts, which show what a text is, without headings. The question of the bin is iOS's own menu.
31. **iPhone, Clipboard: favourites, edit and delete.** iOS's own menu instead of a bubble.
32. **iPhone, Clipboard: edit in the keyboard.** The card becomes the field, and the field the card.
33. **iPhone, Clipboard: button in the strip.** Behind three dots, with Undo and Redo.
34. **Mac, Clipboard: turn it on.** The switch is with the list. macOS says whether it asks first, so then nothing is read.
35. **Mac, Clipboard: panel.** One list on the card, opened with ⌃⌘V or from the menu bar.
36. **Mac, Clipboard: favourites, edit and delete.** The star and the pencil show under the pointer, and a right-click offers the rest.
37. **Mac, Clipboard: edit in the keyboard.** It has no keys of its own. The text is edited on the card.
38. **Mac, Clipboard: button in the strip.** It isn't a keyboard. The button is on the card.
39. **Android, Setup: checklist.** Android asks to turn the keyboard on and to choose it, and has no Full Access.
40. **Android, Setup: the stage.** Not yet: A test on the iPhone first.
41. **Mac, Setup: checklist.** A Mac asks for the microphone. Before macOS 27.3 also for Accessibility, which the shortcut and the typing need; since then macOS asks about each app.
42. **Mac, Setup: the stage.** The Mac's app has no first page.
43. **iPhone, Settings: cleanup.** The three styles are on the first page. The custom prompt is for Polish.
44. **Android, Settings: raw while you speak switch.** Not yet: A test on the iPhone first.
45. **Android, Settings: history switch.** Not yet: A test on the iPhone first.
46. **Mac, Settings: cleanup.** Off, Light, Medium and Strong say how much is cut. There is no custom prompt.
47. **Mac, Settings: longest recording.** Always ten minutes.
48. **Mac, Settings: raw while you speak switch.** Holding the shortcut always types while it is said, and a tap never does.
49. **Mac, Settings: swipe typing switch.** It isn't a keyboard.
50. **Mac, Settings: history switch.** The switch is with the list on the card.
51. **Mac, Settings: clipboard switch.** The switch is with the list on the card.
52. **Mac, The OpenAI key: keep it safe.** It is in the login keychain, which is part of the Mac's own backups.
53. **iPhone, Only on a Mac.** Only the Mac app has this.
54. **Android, Only on a Mac.** Only the Mac app has this.
<!-- /features -->

## Privacy

- **Sent to OpenAI:** the audio you dictate and its text, and the message when you tap Fix. On a Mac also the text that an
  order ("Mic drop, …") is about. What you type or swipe is not sent. When the keyboard opens, it makes an empty request to
  OpenAI (no key, no text) so that dictation starts faster.
- **Your key** is stored encrypted, in the iPhone's Keychain or with a key from Android's Keystore. Only MicDrop can read
  it, and it can't be moved to another device. On a Mac it is in the login keychain, which is part of the Mac's backups.
- **Learned words and History** are kept on the phone. On an iPhone they are part of its normal backups; on Android and
  the Mac they are left out of backups. History keeps the last 200 dictations for 30 days, and you can delete one or all of them in
  the app.
- **Passwords:** there is no mic, Fix, suggestions or learning there.
- **Permissions:** an iPhone needs "Full Access" for the network and the shared Keychain, and Android needs the internet
  and the microphone. A Mac needs the microphone, and Accessibility or, from macOS 27.3 on, your yes for each app. The code is here, so you can check what it does.

## For developers

`./build.sh` checks, tests and builds the apps (`--ios`, `--android` or `--mac` for one).

- `shared/`: what the apps have in common: [features](shared/features/), design, texts, words and test examples.
- `core/swift/` and `core/kotlin/`: logic without UI. `apps/ios/`, `apps/android/` and [`apps/mac/`](apps/mac/README.md): the apps.
- [AGENTS.md](AGENTS.md) has the rules that keep the apps the same, and [CONTRIBUTING.md](CONTRIBUTING.md) how to help.
- Design notes are in `docs/`.

## Licence

[MIT](LICENSE). The swipe word list comes from Android's keyboard under Apache 2.0: see
[THIRD-PARTY.md](THIRD-PARTY.md).
