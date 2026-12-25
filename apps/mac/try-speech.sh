#!/bin/bash
# What would be typed for a folder of sound files (.m4a) or heard texts (.txt)? Uses the saved key (tiny cost).
#   ./try-speech.sh <folder> [app]
#   MICDROP_ENGLISH=on MICDROP_SHORTEN=strong ./try-speech.sh <folder>    with other settings than the usual ones
#   ./try-speech.sh <folder> live [app]    what is shown while the key is held, and when (as long as the longest file)
set -euo pipefail
MODE=MICDROP_BATCH; [ "${2:-}" = "live" ] && { MODE=MICDROP_LIVE; set -- "$1" "${@:3}"; }
APP="${2:-/Applications/MicDrop for Mac.app}"
env "$MODE=$(cd "$1" && pwd)" "$APP/Contents/MacOS/MicDropMac"
