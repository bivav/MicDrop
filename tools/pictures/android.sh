#!/bin/zsh
# Draws every Android scene into a folder: tools/pictures/android.sh <folder> [serial of an emulator or phone]
# Draws with whichever Android is connected; the approved ones come from the version in shared/pictures/README.md.
set -euo pipefail
out=${1:?usage: android.sh <folder> [serial]}; mkdir -p "$out"; out=${out:A}
root=${0:A:h:h:h}
source "$root/tools/android-env.zsh"
adb=($ANDROID_HOME/platform-tools/adb)
[[ -n ${2:-} ]] && adb+=(-s "$2")
id=com.bivav.micdrop.debug
apks=$root/apps/android/app/build/outputs/apk

(cd "$root/apps/android" && ./gradlew -q :app:assembleDebug :app:assembleDebugAndroidTest)
"${adb[@]}" install -r -t "$apks/debug/app-debug.apk" > /dev/null
"${adb[@]}" install -r -t "$apks/androidTest/debug/app-debug-androidTest.apk" > /dev/null

# Nothing may be on its way somewhere when the picture is taken.
scales=(window_animation_scale transition_animation_scale animator_duration_scale)
typeset -A before
for scale in $scales; do before[$scale]=$("${adb[@]}" shell settings get global $scale | tr -d '\r'); done
restore() {
    for scale in $scales; do
        if [[ $before[$scale] == null ]]; then "${adb[@]}" shell settings delete global $scale > /dev/null
        else "${adb[@]}" shell settings put global $scale $before[$scale]; fi
    done
}
trap restore EXIT
for scale in $scales; do "${adb[@]}" shell settings put global $scale 0; done

# The Android made for tests draws nothing until it is told to.
if [[ $("${adb[@]}" shell getprop debug.hwui.drawing_enabled | tr -d '\r') == (0|false) ]]; then
    "${adb[@]}" shell setprop debug.hwui.drawing_enabled 1
fi

"${adb[@]}" shell run-as $id rm -rf files/pictures
result=$("${adb[@]}" shell am instrument -w -e class com.bivav.micdrop.PicturesTest $id.test/com.bivav.micdrop.PretendRunner)
if [[ $result != *"OK ("* ]]; then print -r -- "$result" | head -40; exit 1; fi
rm -f "$out"/*.png(N)
"${adb[@]}" exec-out run-as $id tar -c -C files/pictures . | tar -x -C "$out"
print -r -- "$(ls "$out" | wc -l | tr -d ' ') pictures from Android $("${adb[@]}" shell getprop ro.build.version.release | tr -d '\r') in $out"
