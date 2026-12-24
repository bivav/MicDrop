#!/bin/zsh
# Draws every iPhone scene into a folder: tools/pictures/ios.sh <folder>
# Uses the newest installed iOS simulator. Older than the app's minimum? Then it draws from a throwaway copy with a
# lower minimum, which is good enough to compare before and after a change on the same Mac.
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

source=$root
if (( version < 26 )); then
    source=$work/copy
    rsync -a --delete --exclude .git --exclude .build --exclude .worktrees --exclude docs --exclude apps/android "$root/" "$source/"
    sed -i '' "s/IPHONEOS_DEPLOYMENT_TARGET = 26.0/IPHONEOS_DEPLOYMENT_TARGET = $version.0/" "$source/apps/ios/MicDrop.xcodeproj/project.pbxproj"
    sed -i '' "s/\.iOS(\.v26)/.iOS(.v$version)/" "$source/core/swift/Package.swift"
fi

# Without animations that never end, such as the pulsing star.
xcrun simctl boot "$id" 2>/dev/null || true
xcrun simctl bootstatus "$id" > /dev/null
xcrun simctl spawn "$id" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true

rm -f "$out"/*.png(N)
# Signed to run locally: the scenes need the app's shared folder.
if ! TEST_RUNNER_PICTURES_OUT=$out xcodebuild test -project "$source/apps/ios/MicDrop.xcodeproj" -scheme MicDrop \
    -destination "id=$id" -derivedDataPath "$work/build" -only-testing:MicDropPictures \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= > "$work/log.txt" 2>&1; then
    grep -E "error:|failed" "$work/log.txt" | sort -u | head -20
    echo "The whole log: $work/log.txt"
    exit 1
fi
print -r -- "$(ls "$out" | wc -l | tr -d ' ') pictures from iOS $version in $out"
