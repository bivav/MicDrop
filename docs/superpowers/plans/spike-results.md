# Spike results — in-keyboard recording

Device: iPhone 17 Pro (iPhone18,1), iOS 27.2.1, free personal team signing. Date: 2026-12-18.

| Item | Result | Evidence |
|---|---|---|
| (a) Records from the native button, no tap in the web view | **PASS** | 5 s → 99,756 bytes, 6 chunks, `audio/mp4`, 5.20 s |
| (b) No permission prompt in the keyboard after the app granted mic once | **PASS** | User saw no popups across all runs once Full Access was on |
| (c) 2-minute recording, keyboard not killed, memory < ~40 MB | **PASS** | 125.53 s, 2,881,015 bytes, 126 chunks, peak footprint 13.7 MB |
| (d) Audio is valid and usable for OpenAI | **PASS (format)** | `afinfo`: MPEG-4 (mp4f), 1 ch, 48 kHz AAC, 5.18 s. OpenAI acceptance is checked end to end in Tasks 6–8 with the real key |

Mime type: `audio/mp4` (fragmented MP4, AAC). Chunks concatenate into a valid file.

## Root cause of the first failure

`OverconstrainedError: Invalid constraint` appeared on every attempt at first. The Diagnose button showed `fullAccess=false` and `devices: []`: without Full Access, WebKit in the keyboard sees no capture devices and reports it as an invalid constraint. After turning on Full Access, recording worked on the first try. **The real keyboard must check `hasFullAccess` and show "Turn on Full Access in Settings" rather than a mic error.**

## Notes for later tasks

- Bit rate is about 182 kbps (2 min ≈ 2.9 MB). Setting `audioBitsPerSecond` around 64 kbps on MediaRecorder would cut upload time with no transcription loss. That's Task 7's call.
- The device copy tool can only read the App Group's `Library/` folder, so debug files go under `Library/Caches`.
- No workaround (Step 7) was needed.
