#!/bin/bash
# The app checks itself: presses End and other shortcuts for real and types into its own small window (about a minute).
# Also in a separate, empty Chrome with tools/boxes.html. It stops by itself when another window comes in front.
# It builds the app with these tests in it, as the one people use doesn't have them, and deletes it at the end. macOS gives it
# the permissions of the installed app when both are signed with your certificate and have the same MICDROP_ID.
#   ./selftest.sh         with a pretend OpenAI on this Mac: free, the real key is never read
#   ./selftest.sh window  all but Chrome. Since macOS 27.3 MicDrop has to be allowed for all apps, or its own window gets no keys
#   ./selftest.sh chrome  only that Chrome: the one to use when MicDrop is allowed for some apps, with Chrome among them. macOS
#                         doesn't pass on pressed keys then, so the test hands End to MicDrop itself: try the real key by hand
#   ./selftest.sh live    with the real key, one short sentence (a tiny part of a cent)
#   ./selftest.sh password    only the password box and what comes after it (10 seconds)
#   ./selftest.sh clipboard   only ⌃⌘V and typing what was copied (20 seconds)
#   ./selftest.sh boxes   only listening by itself, in its own window and in that Chrome (40 seconds)
#   ./selftest.sh along   only what is written along while somebody talks, and put right at the pause (40 seconds)
#   ./selftest.sh look    what the open apps tell about their text boxes (kinds and lengths, never the text)
#   ./selftest.sh keys    what macOS lets MicDrop do: notice keys, press keys, and in which apps (10 seconds)
#   ./selftest.sh mic     whether the real microphone gives sound to the recording and to the live words (only counted, 6 seconds)
set -euo pipefail
cd "$(dirname "$0")"
INSTALLED="/Applications/MicDrop for Mac.app"; TESTING="$PWD/../../.build/apps/testing"; APP="$TESTING/MicDrop for Mac.app"; T="$(mktemp -d)"
trap 'kill ${SERVER:-} ${CHROME:-} 2>/dev/null || true; sleep 0.5; rm -rf "$T" "$TESTING" 2>/dev/null || true' EXIT
./build.sh --testing >&2
quit() { WAS=""; pgrep -x MicDropMac >/dev/null && { WAS=1; pkill -x MicDropMac || true; sleep 1; }; true; }
chrome() {
  open -gna "Google Chrome" --args --user-data-dir="$T/chrome" --no-first-run --no-default-browser-check --disable-sync --window-size=700,520 --app="file://$PWD/tools/boxes.html${1:-}"
  for _ in $(seq 1 40); do CHROME="$(pgrep -f "MacOS/Google Chrome --user-data-dir=$T/chrome" | head -1)" && [ -n "$CHROME" ] && break; sleep 0.25; done
}
if [ "${1:-}" = "look" ] || [ "${1:-}" = "mic" ] || [ "${1:-}" = "keys" ]; then
  KIND=MICDROP_LOOK; [ "$1" = "mic" ] && KIND=MICDROP_EAR; [ "$1" = "keys" ] && KIND=MICDROP_KEYS
  ENVS=(--env "$KIND=$T/report.txt")
  [ "$1" = "keys" ] && [ -d "/Applications/Google Chrome.app" ] && { chrome; sleep 2; ENVS+=(--env "MICDROP_TEST_BROWSER=$CHROME"); }
  quit; open "${ENVS[@]}" "$APP"
  for _ in $(seq 1 120); do [ -s "$T/report.txt" ] && break; sleep 0.25; done
  sleep 1; [ -n "$WAS" ] && open "$INSTALLED"; cat "$T/report.txt"; echo; exit
fi
say -o "$T/said.aiff" "um so let's meet on Tuesday, no, Wednesday at six"
afconvert -f adts -d aac -b 64000 -c 1 "$T/said.aiff" "$T/said.aac"
ENVS=(--env "MICDROP_SELFTEST=$T/report.txt" --env "MICDROP_TEST_AUDIO=$T/said.aac")
case "${1:-}" in password|clipboard|chrome|boxes|along) ENVS+=(--env "MICDROP_TEST_ONLY=$1") ;; esac
if [ "${1:-}" != "live" ]; then
  python3 -I tools/pretend_openai.py "$T/port" & SERVER=$!
  for _ in $(seq 1 40); do [ -s "$T/port" ] && break; sleep 0.1; done
  ENVS+=(--env "MICDROP_TEST_SERVER=http://127.0.0.1:$(cat "$T/port")/v1")
  if [ "${1:-}" != "window" ] && [ -d "/Applications/Google Chrome.app" ]; then
    if [ "${1:-}" = "along" ]; then chrome "#along"; else chrome; fi
    ENVS+=(--env "MICDROP_TEST_BROWSER=$CHROME")
  fi
fi
quit
open "${ENVS[@]}" "$APP"
for _ in $(seq 1 800); do [ -s "$T/report.txt" ] && break; sleep 0.25; done
sleep 1
pkill -f ".build/apps/testing/MicDrop for Mac.app/Contents/MacOS/MicDropMac" && sleep 1 || true
[ -n "$WAS" ] && open "$INSTALLED"
[ -s "$T/report.txt" ] || { cat "$T/report.txt.part" 2>/dev/null; echo; echo "FAIL  no report: the app did not finish its test"; exit 1; }
cat "$T/report.txt"; echo
grep -q '^STOPPED' "$T/report.txt" && exit 3
! grep -q '^FAIL' "$T/report.txt"
