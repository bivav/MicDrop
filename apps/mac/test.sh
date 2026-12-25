#!/bin/bash
# The tests of the Mac app, against a pretend OpenAI on this Mac: apps/mac/test.sh
set -euo pipefail
cd "$(dirname "$0")"
T="$(mktemp -d)"; trap 'kill ${SERVER:-} 2>/dev/null || true; rm -rf "$T"' EXIT
say -o "$T/said.aiff" "um so let's meet on Tuesday, no, Wednesday at six"
afconvert -f adts -d aac -b 64000 -c 1 "$T/said.aiff" "$T/said.aac"
python3 -I tools/pretend_openai.py "$T/port" & SERVER=$!
for _ in $(seq 1 40); do [ -s "$T/port" ] && break; sleep 0.1; done
MICDROP_TEST_SERVER="http://127.0.0.1:$(cat "$T/port")/v1" MICDROP_TEST_AUDIO="$T/said.aac" swift test
