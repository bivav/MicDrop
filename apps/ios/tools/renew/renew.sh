#!/bin/zsh
# Keeps MicDrop alive on a free Apple account, whose signing lasts 7 days: when less than KEEP_DAYS are left it
# builds the last commit with a new provisioning profile and installs it over the copy on the phone.
# launchd runs this every hour (see install.sh); most runs only read the saved date and stop.
# Usage: renew.sh <device UDID> [--force]
set -uo pipefail
device=${1:?usage: renew.sh <device UDID> [--force]}
repo=${0:A:h:h:h:h}
bundle=$(sed -nE 's/^ *MICDROP_ID *= *([^ ]+).*/\1/p' "$repo/DictationKeyboard/Local.xcconfig" 2>/dev/null | tail -1)
bundle=${bundle:-com.bivav.dictation}
keep_days=4
work=~/Library/Caches/com.bivav.micdrop.renew
profiles=~/Library/Developer/Xcode/UserData/Provisioning\ Profiles
log=~/Library/Logs/MicDrop-renew.log
mkdir -p "$work"

now=$(date +%s)
expiry=$(cat "$work/expiry" 2>/dev/null || echo 0)
force=0
if [[ ${2:-} == --force || -e $work/force ]]; then force=1; rm -f "$work/force"; fi
(( force || expiry - now < keep_days * 86400 )) || exit 0

say() { print -r -- "$(date '+%F %T') $*" >> "$log" }
limit() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@" }   # limit <seconds> <command...>
expiry_of() {   # seconds since 1970 at which a .mobileprovision file runs out
    security cms -D -i "$1" 2>/dev/null | python3 -c 'import calendar, plistlib, sys
print(calendar.timegm(plistlib.loads(sys.stdin.buffer.read())["ExpirationDate"].timetuple()))'
}
fail() {
    say "not renewed: $1"
    # Silent while there is time to try again; once a day when it is nearly over.
    if (( expiry - now < 36 * 3600 )) && [[ $(cat "$work/warned" 2>/dev/null) != $(date +%F) ]]; then
        date +%F > "$work/warned"
        osascript -e 'display notification "Unlock your iPhone on the same Wi-Fi as this Mac. It will try again within the hour." with title "MicDrop needs renewing"'
    fi
    exit 1
}
[[ -f $log ]] && tail -n 200 "$log" > "$work/log.tmp" && cat "$work/log.tmp" > "$log"

limit 60 xcrun devicectl device info apps --device "$device" > "$work/phone.txt" 2>&1 || fail "phone not reachable"

# The last commit, not the working copy, so half-finished edits never reach the phone.
rm -rf "$work/src" && mkdir "$work/src"
git -C "$repo" archive master DictationKeyboard | tar -x -C "$work/src" || fail "could not read the repository"
cp "$repo/DictationKeyboard/Local.xcconfig" "$work/src/DictationKeyboard/" || fail "Local.xcconfig is missing"

# Xcode reuses a profile until it runs out, so set MicDrop's aside to get new ones. They come back if this fails.
aside="$work/profiles"
restore() { for p in "$aside"/*.mobileprovision(N); do mv -n "$p" "$profiles/"; done }
mkdir -p "$aside"; restore
trap restore EXIT
for p in "$profiles"/*.mobileprovision(N); do
    id=$(security cms -D -i "$p" 2>/dev/null | plutil -extract Entitlements.application-identifier raw - 2>/dev/null)
    [[ ${id#*.} == $bundle || ${id#*.} == $bundle.keyboard ]] && mv "$p" "$aside/"
done

limit 900 xcodebuild -project "$work/src/DictationKeyboard/MicDrop.xcodeproj" -scheme MicDrop \
    -destination "id=$device" -derivedDataPath "$work/build" -allowProvisioningUpdates build > "$work/build.txt" 2>&1 \
    || fail "build failed, see $work/build.txt"
app="$work/build/Build/Products/Debug-iphoneos/MicDrop.app"
a=$(expiry_of "$app/embedded.mobileprovision"); b=$(expiry_of "$app/PlugIns/MicDropKeyboard.appex/embedded.mobileprovision")
[[ -n $a && -n $b ]] || fail "could not read the new expiry date"
new=$(( a < b ? a : b ))
(( new - now > keep_days * 86400 )) || fail "Xcode did not issue a new profile"
limit 180 xcrun devicectl device install app --device "$device" "$app" > "$work/install.txt" 2>&1 \
    || fail "install failed, see $work/install.txt"

trap - EXIT
rm -f "$aside"/*.mobileprovision(N) "$work/warned"
print "$new" > "$work/expiry"
say "renewed until $(date -r "$new" '+%F %H:%M'), commit $(git -C "$repo" rev-parse --short master)"
