# Spike results: hidden web view recorder (Task 1)

Status: **pending — needs Xcode + device.** Steps 1–4 are written; Steps 5–7 (build, device spike, workaround) wait until full Xcode is installed and an iPhone on iOS 26.x is connected.

## Setup to run the spike

1. `cd DictationKeyboard && cp Local.xcconfig.example Local.xcconfig`, then set `DEVELOPMENT_TEAM` to your Team ID.
2. `xcodegen generate`
3. `xcodebuild -scheme DictationApp -destination 'platform=iOS,name=<iPhone>' -allowProvisioningUpdates build`, or Run from Xcode.
4. On the phone: open the app and tap Allow microphone. Then go to Settings → Keyboards, add the keyboard, and turn on Allow Full Access. In Notes, switch to the keyboard and tap Record 5s three times.

## Pass bar

| Item | Check | Result |
|---|---|---|
| (a) | It records from the native button tap | pending — needs Xcode + device |
| (b) | No prompt after the first one | pending — needs Xcode + device |
| (c) | 120 s recording: the keyboard isn't killed, and memory stays under 40 MB (Debug Navigator, attached to the keyboard process) | pending — needs Xcode + device |
| (d) | Chunks written to a temp file, then `curl` to `/v1/audio/transcriptions` (run by the user with their key) returns text | pending — needs Xcode + device |

## Observations

- MIME type reported: pending
- Memory peak during 120 s: pending
- Chunk count / bytes for 5 s: pending
- Step 7 workaround needed (web view as tap target)? pending
- Notes:
