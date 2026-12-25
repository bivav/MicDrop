#!/bin/bash
# The app checks itself: presses End and other shortcuts for real and types into its own small window (about a minute).
# Also in a separate, empty Chrome with tools/boxes.html. It stops by itself when another window comes in front.
# It builds the app with these tests in it, as the one people use doesn't have them, and deletes it at the end. macOS gives it
# the permissions of the installed app when both are signed with your certificate and have the same MICDROP_ID.
#   ./selftest.sh         with a pretend OpenAI on this Mac: free, the real key is never read
#   ./selftest.sh live    with the real key, one short sentence (a tiny part of a cent)
#   ./selftest.sh password    only the password box and what comes after it (10 seconds)
#   ./selftest.sh clipboard   only ⌃⌘V and typing what was copied (20 seconds)
#   ./selftest.sh look    what the open apps tell about their text boxes (kinds and lengths, never the text)
#   ./selftest.sh mic     whether the real microphone gives sound to the recording and to the live words (only counted, 6 seconds)
set -euo pipefail
cd "$(dirname "$0")"
INSTALLED="/Applications/MicDrop for Mac.app"; TESTING="$PWD/../../.build/apps/testing"; APP="$TESTING/MicDrop for Mac.app"; T="$(mktemp -d)"
trap 'kill ${SERVER:-} ${CHROME:-} 2>/dev/null || true; sleep 0.5; rm -rf "$T" "$TESTING" 2>/dev/null || true' EXIT
./build.sh --testing >&2
quit() { WAS=""; pgrep -x MicDropMac >/dev/null && { WAS=1; pkill -x MicDropMac || true; sleep 1; }; true; }
if [ "${1:-}" = "look" ] || [ "${1:-}" = "mic" ]; then
  KIND=MICDROP_LOOK; [ "$1" = "mic" ] && KIND=MICDROP_EAR
  quit; open --env "$KIND=$T/report.txt" "$APP"
  for _ in $(seq 1 120); do [ -s "$T/report.txt" ] && break; sleep 0.25; done
  sleep 1; [ -n "$WAS" ] && open "$INSTALLED"; cat "$T/report.txt"; echo; exit
fi
say -o "$T/said.aiff" "um so let's meet on Tuesday, no, Wednesday at six"
afconvert -f m4af -d aac -b 64000 -c 1 "$T/said.aiff" "$T/said.m4a"
ENVS=(--env "MICDROP_SELFTEST=$T/report.txt" --env "MICDROP_TEST_AUDIO=$T/said.m4a")
case "${1:-}" in password|clipboard) ENVS+=(--env "MICDROP_TEST_ONLY=$1") ;; esac
if [ "${1:-}" != "live" ]; then
  python3 -I tools/pretend_openai.py "$T/port" & SERVER=$!
  for _ in $(seq 1 40); do [ -s "$T/port" ] && break; sleep 0.1; done
  ENVS+=(--env "MICDROP_TEST_SERVER=http://127.0.0.1:$(cat "$T/port")/v1")
  if [ -d "/Applications/Google Chrome.app" ]; then
    open -gna "Google Chrome" --args --user-data-dir="$T/chrome" --no-first-run --no-default-browser-check --disable-sync --window-size=700,520 --app="file://$PWD/tools/boxes.html"
    for _ in $(seq 1 40); do CHROME="$(pgrep -f "MacOS/Google Chrome --user-data-dir=$T/chrome" | head -1)" && [ -n "$CHROME" ] && break; sleep 0.25; done
    ENVS+=(--env "MICDROP_TEST_BROWSER=$CHROME")
  fi
fi
quit
open "${ENVS[@]}" "$APP"
for _ in $(seq 1 520); do [ -s "$T/report.txt" ] && break; sleep 0.25; done
sleep 1
[ -n "$WAS" ] && open "$INSTALLED"
[ -s "$T/report.txt" ] || { echo "FAIL  no report: the app did not finish its test"; exit 1; }
cat "$T/report.txt"; echo
grep -q '^STOPPED' "$T/report.txt" && exit 3
! grep -q '^FAIL' "$T/report.txt"
