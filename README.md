# MicDrop

*Say it, drop the mic, and it's typed.*

A keyboard with a mic, for iPhone and Android. Ramble into it, and it types a clean message in whatever app you're in, without
leaving that app. Made for people who text in **English, Nepali**, or both in the same sentence.

- **Dictation:** drops the "um"s, false starts and corrections ("Tuesday, no, Wednesday"), and keeps your tone. You
  choose how much it tidies up. Say "in Nepali" or "in Hindi" at the end to get that script.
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
    <td align="center"><img src="docs/images/iphone/keyboard.png" width="180" alt="MicDrop's keyboard with word suggestions, the star, the three dots and the mic, on iPhone"><br>The keyboard</td>
    <td align="center"><img src="docs/images/iphone/done.png" width="180" alt="The finished message in the chat, with buttons for other styles, on iPhone"><br>Say it, and it's typed</td>
    <td align="center"><img src="docs/images/android/keyboard.png" width="180" alt="MicDrop's keyboard with word suggestions, the star, the three dots and the mic, on Android"><br>The keyboard</td>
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
| Phone | iOS 26 or later | Android 15 or later |
| How you get it | Build it on a Mac | Build it on a Mac or Linux. A download comes with the first release |
| State | In daily use | New: tested on emulators and a real phone |

## Install on Android

1. Get the code. You need a JDK 17 and the Android SDK, which [Android Studio](https://developer.android.com/studio)
   installs. Then connect your phone with USB debugging turned on:

   ```bash
   git clone https://github.com/bivav/MicDrop.git
   cd MicDrop/apps/android
   export ANDROID_HOME=~/Library/Android/sdk   # on Linux: ~/Android/Sdk
   ./gradlew installDebug
   ```

2. Open MicDrop. Mochi, the little microphone, shows one step at a time: turn on the keyboard, choose it, allow the
   microphone, and add your OpenAI key.
3. After that, the first page shows what each style does with the same sentence, and has a box to try them in.

   <img src="docs/images/android/setup.png" width="200" alt="Setup: Mochi with the four steps around it, and only the OpenAI key left to add, on Android">
   <img src="docs/images/android/home.png" width="200" alt="The first page: Mochi, a sentence as Balanced writes it, the three styles and a box to try them, on Android">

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
4. Open MicDrop on the phone. Mochi, the little microphone, shows one step at a time: turn on the keyboard with Full Access,
   allow the microphone, add your OpenAI key, and say something.
5. After that, the first page shows what each style does with the same sentence, and has a box to try them in. The button
   beside the box closes the keyboard.

   <img src="docs/images/iphone/home.png" width="200" alt="The first page: Mochi, a sentence as Balanced writes it, the three styles and a box to try them, on iPhone">
   <img src="docs/images/iphone/home-try.png" width="200" alt="The first page while writing in the box, with the button that closes the keyboard, on iPhone">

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
    <td align="center"><img src="docs/images/iphone/listening.png" width="200" alt="The mic button listening: Mochi with a moving wave, and a cross beside it, on iPhone"><br>1. Tap the mic and talk</td>
    <td align="center"><img src="docs/images/iphone/writing.png" width="200" alt="Three dots in the mic button while it writes the message, on iPhone"><br>2. Tap the mic again<br>and it writes</td>
    <td align="center"><img src="docs/images/iphone/done.png" width="200" alt="The finished message in the chat, with buttons for other styles, on iPhone"><br>3. Send it, or tap<br>another style</td>
  </tr>
  <tr>
    <th>Android</th>
    <td align="center"><img src="docs/images/android/listening.png" width="200" alt="The mic button listening: Mochi with a moving wave, and a cross beside it, on Android"><br>1. Tap the mic and talk</td>
    <td align="center"><img src="docs/images/android/writing.png" width="200" alt="Three dots in the mic button while it writes the message, on Android"><br>2. Tap the mic again<br>and it writes</td>
    <td align="center"><img src="docs/images/android/done.png" width="200" alt="The finished message in the chat, with buttons for other styles, on Android"><br>3. Send it, or tap<br>another style</td>
  </tr>
</table>

For example, you say: *"um yeah so lets do tuesday no wait wednesday at like six cause im stuck at work till five"*<br>
It types: **"Yeah! Let's do Wednesday at 6, I'm stuck at work till 5."**

- **✕** drops the recording. Nothing is typed.
- The mic button itself listens, so the keys stay where they are. Tap it again when you're done, and Mochi drops out of it.
- **How it's written** is on the ✦ button above the keys. Tap it for the next style, or tap a style after a dictation to rewrite
  what you just said:

  | | |
  |---|---|
  | Raw | Your words as you said them |
  | Balanced | Everything you said, tidied up |
  | Polish | What you meant, clear and to the point. Tap it again for another version |

- **In your own words:** in Settings you can write how Polish should tidy up.
- **Raw while you speak:** a switch in Settings types Raw word by word as you say it. OpenAI charges about four times as much for that.
- **Always write in** English, Hinglish, Hindi, Nepali, Romanized Nepali, Punjabi, Kannada or Japanese, whatever you speak: choose
  it in Settings or behind the three dots. To begin with, it writes the language you spoke.
- **Dictionary:** in Settings, add the names and words it gets wrong, spelled right. They go to OpenAI with what you say, and the
  keyboard suggests them. The words it learned from your writing are there too. They stay on your phone:
  tap one to correct it, or hold it to delete it or add it to yours.
- **Hold the mic** to skip the cleanup altogether.
- **Finish with "in Nepali" or "in Hindi"** to get the message in that script. Without it, both are written in English
  letters. If your sentence is about the language itself, pause before you say it.
- **Start with "mic drop"** to change what is in the box: *"Mic drop, translate this into English"*, *"Mic drop, make this
  formal"*, *"Mic drop, undo"*. It works on the whole message, however you wrote it.
- **Lost something?** Every dictation is in the app under History for 30 days, where you can copy it or retry one that failed. You
  can turn History off: then what you said is deleted once it is typed.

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
- **Fix** corrects the mistakes in the whole message, however you wrote it, and leaves your sentences as they are. It's
  behind the three dots.
- **Star:** opens Raw, Balanced and Polish for a message you typed yourself.
- **Three dots:** Fix, the clipboard, and Undo and Redo for anything you typed, dictated or changed, and the
  language it always writes in. The last row opens MicDrop's settings.
- **Emoji:** tap ☺ beside 123, then 🔍 to search. Hold an emoji to change its skin tone.

<table>
  <tr>
    <th colspan="2">iPhone</th>
    <th colspan="2">Android</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/iphone/fix-before.png" width="180" alt="A message with two typos, and Fix in the menu behind the three dots, on iPhone"><br>Tap the three dots,<br>then Fix…</td>
    <td align="center"><img src="docs/images/iphone/fix-after.png" width="180" alt="The same message corrected, on iPhone"><br>…and it's corrected.<br>Undo is in there too</td>
    <td align="center"><img src="docs/images/android/fix-before.png" width="180" alt="A message with two typos, and Fix in the menu behind the three dots, on Android"><br>Tap the three dots,<br>then Fix…</td>
    <td align="center"><img src="docs/images/android/fix-after.png" width="180" alt="The same message corrected, on Android"><br>…and it's corrected.<br>Undo is in there too</td>
  </tr>
</table>

### Clipboard

Text you copy, ready to use again. It is behind the three dots above the keys and has a page in the app, and it is off until
you turn it on.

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
    <td align="center"><img src="docs/images/iphone/settings.png" width="180" alt="Settings: OpenAI key, the language it writes in, recording length, the Dictionary and swipe typing, on iPhone"><br>Settings</td>
    <td align="center"><img src="docs/images/android/history.png" width="180" alt="History: a list of earlier dictations, on Android"><br>History</td>
    <td align="center"><img src="docs/images/android/settings.png" width="180" alt="Settings: OpenAI key, the language it writes in, recording length, the Dictionary and swipe typing, on Android"><br>Settings</td>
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

<sub>The pictures come from the iPhone simulator and the Android emulator, with example messages and results.</sub>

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
| Feature | iPhone | Android | Mac | Watch |
|---|---|---|---|---|
| [Dictation](shared/features/dictation.md) | ✓ | ✓ | ✓<sup>1</sup> <sup>2</sup> <sup>3</sup> <sup>4</sup> <sup>5</sup> <sup>6</sup> <sup>7</sup> | Partly<sup>8</sup> <sup>9</sup> <sup>10</sup> <sup>11</sup> <sup>12</sup> <sup>13</sup> <sup>14</sup> <sup>15</sup> <sup>16</sup> <sup>17</sup> <sup>18</sup> |
| [Other styles](shared/features/restyle.md) | ✓ | ✓ | Different<sup>19</sup> | Different<sup>20</sup> |
| [Orders](shared/features/orders.md) | ✓ | ✓ | ✓<sup>21</sup> <sup>22</sup> | Not yet<sup>23</sup> <sup>24</sup> <sup>25</sup> |
| [Fix](shared/features/fix.md) | ✓ | ✓ | ✓<sup>26</sup> <sup>27</sup> <sup>28</sup> | Different<sup>29</sup> |
| [Typing](shared/features/typing.md) | ✓<sup>30</sup> | ✓ | Different<sup>31</sup> | Partly<sup>32</sup> <sup>33</sup> <sup>34</sup> <sup>35</sup> <sup>36</sup> <sup>37</sup> <sup>38</sup> <sup>39</sup> <sup>40</sup> |
| [Swipe typing](shared/features/swipe.md) | ✓ | ✓ | Different<sup>31</sup> | Different<sup>41</sup> |
| [Suggestions](shared/features/suggestions.md) | ✓ | ✓<sup>42</sup> | Different<sup>31</sup> | Different<sup>41</sup> |
| [Learned words](shared/features/learned-words.md) | ✓ | ✓ | Different<sup>31</sup> | Different<sup>41</sup> |
| [Dictionary](shared/features/dictionary.md) | ✓ | ✓ | ✓<sup>43</sup> <sup>44</sup> <sup>45</sup> <sup>46</sup> | Partly<sup>47</sup> <sup>48</sup> <sup>49</sup> <sup>50</sup> |
| [Emoji](shared/features/emoji.md) | ✓ | ✓ | Different<sup>31</sup> | Different<sup>51</sup> |
| [History](shared/features/history.md) | ✓ | ✓ | ✓<sup>52</sup> <sup>53</sup> <sup>54</sup> | Partly<sup>55</sup> <sup>56</sup> <sup>57</sup> <sup>58</sup> <sup>59</sup> |
| [Clipboard](shared/features/clipboard.md) | ✓ | ✓<sup>60</sup> | Partly<sup>61</sup> <sup>62</sup> <sup>63</sup> <sup>64</sup> <sup>65</sup> <sup>66</sup> <sup>67</sup> <sup>68</sup> | Different<sup>69</sup> |
| [Setup](shared/features/setup.md) | ✓ | ✓ | ✓<sup>70</sup> <sup>71</sup> | Partly<sup>72</sup> <sup>73</sup> <sup>74</sup> |
| [Settings](shared/features/settings.md) | ✓ | ✓ | Partly<sup>75</sup> <sup>76</sup> <sup>77</sup> <sup>78</sup> <sup>79</sup> <sup>80</sup> <sup>81</sup> <sup>82</sup> <sup>83</sup> <sup>84</sup> <sup>85</sup> | ✓<sup>86</sup> <sup>87</sup> <sup>88</sup> <sup>89</sup> <sup>90</sup> <sup>91</sup> <sup>92</sup> <sup>93</sup> <sup>94</sup> <sup>95</sup> <sup>96</sup> |
| [The OpenAI key](shared/features/key-storage.md) | ✓ | ✓ | ✓<sup>97</sup> | Different<sup>98</sup> |
| [Only on a Mac](shared/features/mac.md) | Different<sup>99</sup> | Different<sup>100</sup> | ✓ | Different<sup>101</sup> |
| [Icons](shared/features/icons.md) | ✓ | ✓ | ✓ | Not yet<sup>102</sup> <sup>103</sup> <sup>104</sup> |
| [On the watch](shared/features/wear.md) | Different<sup>105</sup> | ✓<sup>106</sup> <sup>107</sup> <sup>108</sup> <sup>109</sup> <sup>110</sup> | Different<sup>111</sup> | ✓ |

1. **Mac, Dictation: start and finish.** A key starts and ends it, and the pointer shows that it listens. There is no voice screen, and a second tap always ends it.
2. **Mac, Dictation: raw.** Holding the key types the words while they are said, with their commas and full stops: a Mac writes more than chats.
3. **Mac, Dictation: levels.** Off, Light, Medium and Strong say how much is cut. There is no custom prompt.
4. **Mac, Dictation: language.** Always English letters: “in Nepali” at the end is typed as words. A switch translates everything into English.
5. **Mac, Dictation: always in one language.** A switch, for English only: everything after a tap. “in Nepali” at the end is typed as words.
6. **Mac, Dictation: never in the wrong place.** The words are copied too, not only kept in History. When an app doesn't say which box has the cursor, only the app is checked.
7. **Mac, Dictation: interruptions.** What was interrupted waits on the card for a click.
8. **Watch, Dictation: start and finish.** Not yet: Not built yet: #46.
9. **Watch, Dictation: raw is typed while it is said.** The phone writes once you are done: nothing is typed while you talk, so the recording goes over the watch's link only once.
10. **Watch, Dictation: raw.** Not yet: Not built yet: #46.
11. **Watch, Dictation: levels.** Not yet: Not built yet: #46.
12. **Watch, Dictation: language.** Not yet: Not built yet: #46.
13. **Watch, Dictation: always in one language.** Not yet: Not built yet: #46.
14. **Watch, Dictation: names spelled right.** Not yet: Not built yet: #46.
15. **Watch, Dictation: cancel.** Not yet: Not built yet: #46.
16. **Watch, Dictation: never in the wrong place.** Not yet: Not built yet: #46.
17. **Watch, Dictation: interruptions.** Not yet: Not built yet: #46.
18. **Watch, Dictation: errors.** Not yet: Not built yet: #46.
19. **Mac, Other styles.** Say it instead: “Mic drop, make this shorter.”
20. **Watch, Other styles.** No room for the styles on a watch: it writes in the style chosen on the phone.
21. **Mac, Orders: change the text.** The selected text too, and it can copy the result: see Orders of the Mac.
22. **Mac, Orders: undo by voice.** ⌘Z brings the old text back.
23. **Watch, Orders: say it.** Not yet: After the first version: #46.
24. **Watch, Orders: change the text.** Not yet: After the first version: #46.
25. **Watch, Orders: undo by voice.** Not yet: After the first version: #46.
26. **Mac, Fix: button.** Say “Mic drop, fix it”. ⌘Z brings the old text back.
27. **Mac, Fix: fix and undo.** Say “Mic drop, fix it”. ⌘Z brings the old text back.
28. **Mac, Fix: polish.** Say it instead: “Mic drop, make this sound better.”
29. **Watch, Fix.** No room for the Fix button on a watch.
30. **iPhone, Typing: boxes for passwords.** iPhone shows its own keyboard for passwords.
31. **Mac, Typing, Swipe typing, Suggestions, Learned words, Emoji.** It isn't a keyboard.
32. **Watch, Typing: keys.** It has no keys: Use keys in its options opens the watch's own keyboard.
33. **Watch, Typing: shift and capitals.** It has no keys: Use keys in its options opens the watch's own keyboard.
34. **Watch, Typing: space.** Not yet: Not built yet: #46. In its options.
35. **Watch, Typing: delete.** Not yet: Not built yet: #46. In its options.
36. **Watch, Typing: undo and redo.** Not yet: Not built yet: #46. In its options.
37. **Watch, Typing: return.** The app on the watch has its own button to send.
38. **Watch, Typing: boxes for numbers.** It has no keys: Use keys in its options opens the watch's own keyboard.
39. **Watch, Typing: without keys.** It has no keys: Use keys in its options opens the watch's own keyboard.
40. **Watch, Typing: boxes for passwords.** It has no keys: Use keys in its options opens the watch's own keyboard.
41. **Watch, Swipe typing, Suggestions, Learned words.** It has no keys: Use keys in its options opens the watch's own keyboard.
42. **Android, Suggestions: where they come from.** Android has no spell checker like the iPhone's: the 50,000 words for swiping finish and correct words instead.
43. **Mac, Dictionary: your words.** On the card, in the place of the settings.
44. **Mac, Dictionary: suggested and swiped.** It isn't a keyboard.
45. **Mac, Dictionary: learned from your writing.** It isn't a keyboard.
46. **Mac, Dictionary: search.** Its list is short, on the card.
47. **Watch, Dictionary: your words.** Not yet: Not built yet: #46. The phone's words are used.
48. **Watch, Dictionary: suggested and swiped.** It has no keys: Use keys in its options opens the watch's own keyboard.
49. **Watch, Dictionary: learned from your writing.** It has no keys: Use keys in its options opens the watch's own keyboard.
50. **Watch, Dictionary: search.** On the phone: the watch uses what is set there.
51. **Watch, Emoji.** No room for the emoji panel: the watch's own keyboard has emoji.
52. **Mac, History: list.** It can be searched and turned off, and doesn't show how long each one was.
53. **Mac, History: turned off.** The switch is with the list on the card.
54. **Mac, History: try again.** What was interrupted waits for a click.
55. **Watch, History: list.** Not yet: Not built yet: #46. What is said on the watch is kept in the phone's History.
56. **Watch, History: one dictation.** History is on the phone.
57. **Watch, History: turned off.** History is on the phone.
58. **Watch, History: try again.** History is on the phone.
59. **Watch, History: backups.** History is on the phone.
60. **Android, Clipboard: iphone asks once.** Android asks nobody.
61. **Mac, Clipboard: turn it on.** The switch is with the list. macOS says whether it asks first, so then nothing is read.
62. **Mac, Clipboard: iphone asks once.** The Mac asks nobody.
63. **Mac, Clipboard: panel.** One list on the card, opened with ⌃⌘V or from the menu bar.
64. **Mac, Clipboard: clipboard tab.** The list is on the card.
65. **Mac, Clipboard: favourites, edit and delete.** The star and the pencil show under the pointer, and a right-click offers the rest.
66. **Mac, Clipboard: names.** Not yet: A test on the iPhone first.
67. **Mac, Clipboard: edit in the keyboard.** It has no keys of its own. The text is edited on the card.
68. **Mac, Clipboard: button in the strip.** It isn't a keyboard. The button is on the card.
69. **Watch, Clipboard.** A watch has no clipboard to keep: the clipboard is on the phone.
70. **Mac, Setup: checklist.** A Mac asks for the microphone. Before macOS 27.3 also for Accessibility, which the shortcut and the typing need; since then macOS asks about each app.
71. **Mac, Setup: the stage.** The Mac's app has no first page.
72. **Watch, Setup: checklist.** Not yet: Not built yet: #46. Without MicDrop or a key on the phone, the keyboard says so.
73. **Watch, Setup: the stage.** Setup is on the phone.
74. **Watch, Setup: privacy.** Setup is on the phone.
75. **Mac, Settings: from the keyboard.** It isn't a keyboard. Settings are on the card.
76. **Mac, Settings: cleanup.** Off, Light, Medium and Strong say how much is cut. There is no custom prompt.
77. **Mac, Settings: longest recording.** Always ten minutes.
78. **Mac, Settings: raw while you speak switch.** Holding the shortcut always types while it is said, and a tap never does.
79. **Mac, Settings: always write in.** A switch, for English only.
80. **Mac, Settings: dictionary.** On the card, in the place of the settings.
81. **Mac, Settings: swipe typing switch.** It isn't a keyboard.
82. **Mac, Settings: history switch.** The switch is with the list on the card.
83. **Mac, Settings: clipboard switch.** The switch is with the list on the card.
84. **Mac, Settings: advanced.** It isn't a keyboard.
85. **Mac, Settings: version.** Not yet: The card has no place for it yet. Finder shows the number, without the commit.
86. **Watch, Settings: from the keyboard.** Settings are on the phone, and the watch uses them.
87. **Watch, Settings: cleanup.** Settings are on the phone, and the watch uses them.
88. **Watch, Settings: longest recording.** Settings are on the phone, and the watch uses them.
89. **Watch, Settings: raw while you speak switch.** Settings are on the phone, and the watch uses them.
90. **Watch, Settings: always write in.** Settings are on the phone, and the watch uses them.
91. **Watch, Settings: dictionary.** Settings are on the phone, and the watch uses them.
92. **Watch, Settings: swipe typing switch.** Settings are on the phone, and the watch uses them.
93. **Watch, Settings: history switch.** Settings are on the phone, and the watch uses them.
94. **Watch, Settings: clipboard switch.** Settings are on the phone, and the watch uses them.
95. **Watch, Settings: advanced.** Settings are on the phone, and the watch uses them.
96. **Watch, Settings: version.** The watch has no Settings: it is set up in MicDrop on the phone, whose Settings say the build.
97. **Mac, The OpenAI key: keep it safe.** It is in the login keychain, which is part of the Mac's own backups.
98. **Watch, The OpenAI key.** The key never comes to the watch: it stays on the phone, which sends to OpenAI.
99. **iPhone, Only on a Mac.** Only the Mac app has this.
100. **Android, Only on a Mac.** Only the Mac app has this.
101. **Watch, Only on a Mac.** Only on a Mac.
102. **Watch, Icons: one set.** Not yet: Not built yet: #46.
103. **Watch, Icons: app icon.** Not yet: Not built yet: #46.
104. **Watch, Icons: filled when chosen.** Not yet: Not built yet: #46.
105. **iPhone, On the watch.** Apple doesn't let apps replace the Apple Watch's keyboard (#46).
106. **Android, On the watch: the app on the watch.** On the watch: apps/wear. The phone's own Setup is in Setup.
107. **Android, On the watch: the keyboard.** On the watch: apps/wear. The phone writes for it, see The phone writes.
108. **Android, On the watch: listening.** On the watch: apps/wear. The phone writes for it, see The phone writes.
109. **Android, On the watch: when the phone isn't near.** On the watch: apps/wear. The phone writes for it, see The phone writes.
110. **Android, On the watch: options.** On the watch: apps/wear. The phone writes for it, see The phone writes.
111. **Mac, On the watch.** Only on a watch.
<!-- /features -->

## Privacy

- **Sent to OpenAI:** the audio you dictate and its text, and the message when you tap Fix. Also the text that an
  order ("Mic drop, …") is about. What else you type or swipe is not sent. When the keyboard opens, it makes an empty request to
  OpenAI (no key, no text) so that dictation starts faster.
- **Your key** is stored encrypted, in the iPhone's Keychain or with a key from Android's Keystore. Only MicDrop can read
  it, and it can't be moved to another device. On a Mac it is in the login keychain, which is part of the Mac's backups.
- **Learned words and History** are kept on the phone, and are part of its normal backups. Android only puts them in a backup
  that is encrypted with the phone's lock. The Mac leaves them out of backups. History keeps the last 200 dictations for 30 days, and you can delete one or all of them in
  the app.
- **Passwords:** there is no mic, Fix, suggestions or learning there.
- **Permissions:** an iPhone needs "Full Access" for the network and the shared Keychain, and Android needs the internet
  and the microphone. Android can also let MicDrop read your contacts, to suggest their names: it is optional, and they never leave the phone. A Mac needs the microphone, and Accessibility or, from macOS 27.3 on, your yes for each app. The code is here, so you can check what it does.

## For developers

`./build.sh` checks, tests and builds the apps (`--ios`, `--android` or `--mac` for one).

- `shared/`: what the apps have in common: [features](shared/features/), design, texts, words and test examples.
- `core/swift/` and `core/kotlin/`: logic without UI. `apps/ios/`, `apps/android/` and [`apps/mac/`](apps/mac/README.md): the apps.
- [AGENTS.md](AGENTS.md) has the rules that keep the apps the same, and [CONTRIBUTING.md](CONTRIBUTING.md) how to help.
- Design notes are in `docs/`.

## Licence

[MIT](LICENSE). The swipe word list comes from Android's keyboard under Apache 2.0: see
[THIRD-PARTY.md](THIRD-PARTY.md).
