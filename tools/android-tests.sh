#!/bin/zsh
# Runs the tests that use the real keyboard, on an emulator or phone: tools/android-tests.sh [serial]
# They use a separate app (MicDrop's debug build) with its own folder and a pretend OpenAI, and never cost money.
set -euo pipefail
root=${0:A:h:h}
source "$root/tools/android-env.zsh"
adb=($ANDROID_HOME/platform-tools/adb)
[[ -n ${1:-} ]] && adb+=(-s "$1")
id=com.bivav.micdrop.debug
apks=$root/apps/android/app/build/outputs/apk
(cd "$root/apps/android" && ./gradlew -q :app:assembleDebug :app:assembleDebugAndroidTest)
"${adb[@]}" install -r -t "$apks/debug/app-debug.apk"
"${adb[@]}" install -r -t "$apks/androidTest/debug/app-debug-androidTest.apk"
"${adb[@]}" logcat -c || true
result=$("${adb[@]}" shell am instrument -w -e notClass com.bivav.micdrop.PicturesTest $id.test/com.bivav.micdrop.PretendRunner) || result+=$'\n'"The emulator or phone went away in the middle of the tests."
print -r -- "$result"
[[ $result == *"OK ("* ]] && exit
# These tests type and say only made-up things, so the log holds nothing private of theirs.
log=$root/.build/logs/android-system-log.txt; mkdir -p "${log:h}"
"${adb[@]}" logcat -d > "$log"
echo "What Android wrote meanwhile: $log"
exit 1
