#!/bin/bash
# What would be typed for a folder of sound files (.m4a) or heard texts (.txt)? Uses the saved key (tiny cost).
#   ./try-speech.sh <folder>
#   MICDROP_ENGLISH=on MICDROP_SHORTEN=strong ./try-speech.sh <folder>    with other settings than the usual ones
#   MICDROP_HINTS="Mic drop,Mike" ./try-speech.sh <folder>    with other words that the speech model listens for, or "" for none
#   ./try-speech.sh <folder> live    what is shown while the key is held, and when (as long as the longest file)
# It builds the app with this in it, as the one people use doesn't have it, and deletes it at the end. The key is the one that the
# installed app saved, if both are signed with your certificate and have the same MICDROP_ID.
set -euo pipefail
FOLDER="$(cd "$1" && pwd)"; MODE=MICDROP_BATCH; [ "${2:-}" = "live" ] && MODE=MICDROP_LIVE
cd "$(dirname "$0")"; TESTING="../../.build/apps/testing"; trap 'rm -rf "$TESTING"' EXIT
./build.sh --testing >&2
env "$MODE=$FOLDER" "$TESTING/MicDrop for Mac.app/Contents/MacOS/MicDropMac"
