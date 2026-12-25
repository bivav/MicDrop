#!/bin/bash
# Pictures of the card in every state, light and dark, with made-up dictations: ./pictures.sh <folder> [part of a name]
# "mic" as the name: Mochi, from asleep to loud; "hop": Mochi coming, listening and dropped, behind all windows
# "note" as the name: the words next to the pointer; "words": those that are shown while the key is held
# "clear" as the name: the three looks of Clear
# "live" as the name: the real card, Mochi and words on the real screen, for five seconds, over a sheet that hides what is there
set -euo pipefail
mkdir -p "$1"; OUT="$(cd "$1" && pwd)"; cd "$(dirname "$0")"
TESTING="../../.build/apps/testing"; trap 'rm -rf "$TESTING"' EXIT
./build.sh --testing >&2
export MICDROP_PICTURES_TO="$OUT" MICDROP_PICTURE="${2:-}"
"$TESTING/MicDrop for Mac.app/Contents/MacOS/MicDropMac" & PID=$!
( sleep 60; kill $PID ) >/dev/null 2>&1 & LIMIT=$!
wait $PID || true; kill $LIMIT 2>/dev/null || true
ls "$OUT"
