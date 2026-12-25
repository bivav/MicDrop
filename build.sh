#!/bin/zsh
# Checks, tests and builds MicDrop for every phone and the Mac: ./build.sh, or ./build.sh --ios / --android / --mac for one.
# On a Mac it also draws the iPhone's screens. With an emulator or phone connected, it draws Android's too and runs the
# tests that need one. Logs and pictures: .build/. The apps: .build/apps/.
set -uo pipefail
cd "${0:A:h}"
[[ $# -le 1 && ${1:---ios} == (--ios|--android|--mac) ]] || { echo "usage: ./build.sh [--ios|--android|--mac]"; exit 2; }
only=${1:-}
source tools/android-env.zsh
logs=$PWD/.build/logs; mkdir -p "$logs" .build/apps

# step <name> <command…>: says how it went, and shows the end of its log when it failed.
step() {
    local name=$1 started=$SECONDS; shift
    local log="$logs/${name// /-}.txt"
    if "$@" > "$log" 2>&1; then
        print -r -- "✓ $name ($((SECONDS - started)) s)"
    else
        local why=$(grep -E '✘|(^|: )error: |^e: |FAILED|FAIL:|Error in|Error:|^ *> [A-Z]|failed verification|^    - |changed$|^- ' "$log" | cut -c1-400 | head -20)
        print -r -- "✗ $name"$'\n'"${why:-$(grep -vE '^\s*$' "$log" | tail -30)}"$'\n'"The whole log: $log"
        return 1
    fi
}

tool_tests() { python3 -I -m unittest discover -s tools/tests; }

ios_app() {
    # No signing, so no Apple account is needed; this only shows that it builds.
    xcodebuild build -quiet -project apps/ios/MicDrop.xcodeproj -scheme MicDrop -configuration Release \
        -destination generic/platform=iOS -derivedDataPath .build/ios CODE_SIGNING_ALLOWED=NO
}
ios() {
    step "iPhone logic" swift test --package-path core/swift &&
    step "iPhone app" ios_app &&
    step "iPhone pictures" tools/pictures/check.sh ios
}

mac() {
    step "Mac tests" apps/mac/test.sh &&
    step "Mac app" apps/mac/build.sh
}

gradle() { (cd apps/android && ./gradlew --console=plain "$@"); }
android_app() {
    gradle :app:lintDebug :app:testDebugUnitTest :app:assembleDebug :app:assembleDebugAndroidTest :app:assembleRelease &&
    cp apps/android/app/build/outputs/apk/debug/app-debug.apk .build/apps/MicDrop-debug.apk
}
android() {
    step "Android logic" gradle :core:test &&
    step "Android app" android_app || return 1
    local adb=$ANDROID_HOME/platform-tools/adb serial
    local phones=(${(f)"$("$adb" devices 2>/dev/null | awk '$2 == "device" {print $1}')"})
    if (( ! $#phones )); then
        echo "– Android on a phone: skipped, no emulator or phone is connected"
        return 0
    fi
    # Built above, so the phones only install, and can work at the same time.
    local jobs=() job result=0
    for serial in $phones; do
        { step "Android tests on $serial" tools/android-tests.sh "$serial" &&
          step "Android pictures on $serial" tools/pictures/check.sh android "$serial"; } &
        jobs+=($!)
    done
    for job in $jobs; do wait $job || result=1; done
    return $result
}

step "Same on every phone" tools/parity/check.py && step "Tools" tool_tests || exit 1

# Each app's steps wait for nothing from another's.
running=()
if [[ -z $only || $only == --ios ]]; then
    if [[ $OSTYPE == darwin* ]]; then ios & running+=($!)
    elif [[ $only == --ios ]]; then echo "The iPhone app needs a Mac."; exit 1
    else echo "– iPhone: skipped, it needs a Mac"; fi
fi
if [[ -z $only || $only == --android ]]; then android & running+=($!); fi
if [[ -z $only || $only == --mac ]]; then
    if [[ $OSTYPE == darwin* ]] && (( $(sw_vers -productVersion | cut -d. -f1) >= 26 )); then mac & running+=($!)
    elif [[ $only == --mac ]]; then echo "The Mac app needs a Mac with macOS 26."; exit 1
    else echo "– Mac: skipped, it needs macOS 26"; fi
fi
failed=0
for job in $running; do wait $job || failed=1; done
(( failed )) || echo "Everything passed."
exit $failed
