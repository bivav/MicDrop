#!/bin/zsh
# Draws every iPhone scene into a folder: tools/pictures/ios.sh <folder>
# Uses the newest installed iOS simulator. It has to be iOS 26 or later: the app is made of glass, which older ones don't have.
set -euo pipefail
out=${1:?usage: ios.sh <folder>}; mkdir -p "$out"; out=${out:A}
root=${0:A:h:h:h}
work=${PICTURES_WORK:-$root/.build/pictures}; mkdir -p "$work"

read -r id version <<< "$(python3 -I - <<'PY'
import json, pathlib, re, subprocess, sys
def simctl(kind): return json.loads(subprocess.check_output(["xcrun", "simctl", "list", kind, "available", "--json"]))[kind]
# The recorder needs Swift's WebKit library, which one iOS 18 simulator lacks.
usable = {r["identifier"]: [int(n) for n in r["version"].split(".")] for r in simctl("runtimes")
          if r["platform"] == "iOS" and pathlib.Path(r["runtimeRoot"], "usr/lib/swift/libswiftWebKit.dylib").exists()}
found = [(usable[runtime], d["name"], d["udid"]) for runtime, devices in simctl("devices").items() if runtime in usable
         for d in devices if re.fullmatch(r"iPhone \d+ Pro", d["name"])]
if not found: sys.exit("No usable iPhone Pro simulator is installed.")
version, _, udid = max(found)
print(udid, version[0])
PY
)"
[[ -n $id ]] || exit 1

(( version >= 26 )) || { echo "The pictures need an iPhone Pro simulator with iOS 26 or later. Xcode has it under Settings > Components."; exit 1; }

# Without animations that never end, such as the pulsing star.
xcrun simctl boot "$id" 2>/dev/null || true
xcrun simctl bootstatus "$id" > /dev/null
xcrun simctl spawn "$id" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
# What VoiceOver reads, which the tests find buttons by. iOS only makes it when something asks for it.
xcrun simctl spawn "$id" defaults write com.apple.Accessibility AccessibilityEnabled -bool true
xcrun simctl spawn "$id" defaults write com.apple.Accessibility ApplicationAccessibilityEnabled -bool true

rm -f "$out"/*.png(N)
# Signed to run locally: the scenes need the app's shared folder.
if ! TEST_RUNNER_PICTURES_OUT=$out xcodebuild test -project "$root/apps/ios/MicDrop.xcodeproj" -scheme MicDrop \
    -destination "id=$id" -derivedDataPath "$work/build" -only-testing:MicDropPictures \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= > "$work/log.txt" 2>&1; then
    grep -E "error:|failed" "$work/log.txt" | sort -u | head -20
    echo "The whole log: $work/log.txt"
    exit 1
fi
print -r -- "$(ls "$out" | wc -l | tr -d ' ') pictures from iOS $version in $out"
