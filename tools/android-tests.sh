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
raw=$root/.build/logs/android-tests.txt; mkdir -p "${raw:h}"; : > "$raw"
# Says how each test went as soon as it is over: an emulator can stop, or be so slow that nobody waits for the end.
run() {
    local part=$raw.part
    { "${adb[@]}" shell am instrument -w -r -e "$@" $id.test/com.bivav.micdrop.PretendRunner ||
        echo "The emulator or phone went away in the middle of the tests." } | tee "$part" | {
        began=$SECONDS isOver=0
        while IFS= read -r line; do
            case $line in
                'INSTRUMENTATION_STATUS: class='*) class=${line##*.} ;;
                'INSTRUMENTATION_STATUS: test='*) test=${line#*test=} ;;
                'INSTRUMENTATION_STATUS_CODE: 1') began=$SECONDS ;;
                'INSTRUMENTATION_STATUS_CODE: 0') echo "passed $class.$test, $((SECONDS - began)) s" ;;
                'INSTRUMENTATION_STATUS_CODE: -'*) echo "FAILED $class.$test, $((SECONDS - began)) s" ;;
                INSTRUMENTATION_RESULT:*|INSTRUMENTATION_FAILED:*|'The emulator or phone went away'*) isOver=1 ;;
            esac
            (( isOver )) && print -r -- "$line"
        done
    } || true
    cat "$part" >> "$raw"
    grep -q '^OK (' "$part"
}
# These look at what is on the screen. The Android made for tests draws nothing until it is told to, which makes the others quick.
seen=com.bivav.micdrop.HomeRestTest,com.bivav.micdrop.MochiSeatTest
passed=1
run notClass com.bivav.micdrop.PicturesTest,$seen || passed=0
if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    # Its emulator has no graphics card, and stopped in the middle of Mochi's moves. The pictures still show it there.
    echo "Not run on GitHub, only by ./build.sh: ${seen//com.bivav.micdrop./}"
else
    if [[ $("${adb[@]}" shell getprop debug.hwui.drawing_enabled | tr -d '\r') == (0|false) ]]; then
        "${adb[@]}" shell setprop debug.hwui.drawing_enabled 1
    fi
    run class $seen || passed=0
fi
(( passed )) && exit
# These tests type and say only made-up things, so the log holds nothing private of theirs.
log=$root/.build/logs/android-system-log.txt; mkdir -p "${log:h}"
"${adb[@]}" get-state > /dev/null 2>&1 || { echo "It is gone, and with it what Android wrote."; exit 1; } # else adb waits for it
"${adb[@]}" logcat -d > "$log"
echo "What Android wrote meanwhile: $log"
exit 1
