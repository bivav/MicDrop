#!/bin/zsh
# Tests renew.sh in a throwaway home and repository, with stand-ins for Xcode, the phone and the Mac's notifications.
# Usage: test.sh
set -uo pipefail
here=${0:A:h}
project=$(git -C "$here" rev-parse --show-prefix); project=${${project%/}:h:h}   # where the iPhone project is in the repository
all=$(mktemp -d); trap 'rm -rf "$all"' EXIT
failed=0

stub() { cat > "$bin/$1"; chmod +x "$bin/$1" }
profile() { print "<plist version=\"1.0\"><dict><key>ExpirationDate</key><date>$(date -u -r $(( $(date +%s) + $1 * 86400 )) +%FT%TZ)</date></dict></plist>" }

# setup <hours left>: a fresh home whose phone answers and whose build works
setup() {
    export T=$(mktemp -d "$all/XXXXXX"); bin=$T/bin
    work=$T/home/Library/Caches/com.bivav.micdrop.renew; log=$T/home/Library/Logs/MicDrop-renew.log
    mkdir -p "$bin" "$work" "${log:h}" "$T/repo/$project/Tools/renew"
    print $(( $(date +%s) + $1 * 3600 )) > "$work/expiry"
    print "MICDROP_ID = com.example.test" > "$T/repo/$project/Local.xcconfig"
    cp "$here/renew.sh" "$T/repo/$project/Tools/renew/"
    git -C "$T/repo" init -q -b master
    git -C "$T/repo" add . && git -C "$T/repo" -c user.name=test -c user.email=test@example.com commit -qm test
    profile 7 > "$T/new.mobileprovision"
    : > "$T/notified"; : > "$T/builds"; print ok > "$T/result"

    stub ioreg <<< '#!/bin/zsh
        [[ -e $T/locked ]] && s=Yes || s=No
        print "    \"IOConsoleLocked\" = $s"'
    stub sleep <<< '#!/bin/zsh
        print x >> $T/slept; (( $(wc -l < $T/slept) >= 3 )) && rm -f $T/locked; exit 0'
    stub osascript <<< '#!/bin/zsh
        print -r -- "$*" >> $T/notified'
    stub security <<< '#!/bin/zsh
        cat "${@[-1]}"'
    stub xcrun <<< '#!/bin/zsh
        [[ ! -e $T/phone-away ]]'
    stub xcodebuild <<< '#!/bin/zsh
        print x >> $T/builds
        result=$(cat $T/result)
        [[ $result == locks-midway ]] && touch $T/locked
        [[ -e $T/locked ]] && result="No Accounts: Add a new account in Accounts settings."   # what Xcode really says then
        [[ $result == ok ]] || { print "MicDrop.xcodeproj: error: $result"; exit 65 }
        app=${@[$@[(i)-derivedDataPath]+1]}/Build/Products/Debug-iphoneos/MicDrop.app
        mkdir -p $app/PlugIns/MicDropKeyboard.appex
        cp $T/new.mobileprovision $app/embedded.mobileprovision
        cp $T/new.mobileprovision $app/PlugIns/MicDropKeyboard.appex/embedded.mobileprovision'
}
renew() { HOME=$T/home PATH=$bin:$PATH /usr/bin/perl -e 'alarm 20; exec @ARGV' /bin/zsh "$T/repo/$project/Tools/renew/renew.sh" PHONE }
check() {   # check <what should be true> <command...>
    if "${@:2}"; then print "  ok    $1"; else print "  FAIL  $1"; failed=1; fi
}
count() { wc -l < "$T/$1" | tr -d ' ' }
is() { [[ $1 == $2 ]] }
has() { grep -qF -- "$2" "$1" }
hasnt() { ! has "$@" }

print "Plenty of time left"; setup 100; renew
check "does nothing" is $(count builds) 0

print "Due"; setup 80; renew
check "renews" has "$log" "renewed until"
check "says nothing" is $(count notified) 0

print "Mac locked"; setup 80; touch "$T/locked"; renew
check "waits, then renews once it is unlocked" has "$log" "renewed until"
check "builds only once" is $(count builds) 1
check "no false failure in the log" hasnt "$log" "not renewed"
check "says nothing" is $(count notified) 0

print "Mac locked during the build"; setup 80; print locks-midway > "$T/result"; renew
check "logs the real reason" has "$log" "not renewed: the Mac was locked during the build"
check "does not ask for a sign-in" is $(count notified) 0

for message in "No Accounts: Add a new account in Accounts settings." 'No Account for Team "ABCDE12345".' \
    'Unable to log in with account "someone". The login details for account "someone" were rejected.'; do
    print "Signed out: $message"; setup 80; print -r -- "$message" > "$T/result"; renew
    check "asks for a sign-in straight away" has "$T/notified" "Accounts"
    check "logs it" has "$log" "not renewed: Xcode needs you to sign in"
    renew
    check "asks once a day" is $(count notified) 1
done

print "Build broken, time left"; setup 80; print "cannot find 'x' in scope" > "$T/result"; renew
check "says nothing yet" is $(count notified) 0

print "Build broken, nearly over"; setup 30; print "cannot find 'x' in scope" > "$T/result"; renew
check "points to the log" has "$T/notified" "MicDrop-renew.log"
check "does not blame the iPhone" hasnt "$T/notified" "iPhone"

print "Phone away, time left"; setup 80; touch "$T/phone-away"; renew
check "says nothing yet" is $(count notified) 0

print "Phone away, nearly over"; setup 30; touch "$T/phone-away"; renew; renew
check "asks to unlock the iPhone, once a day" is $(count notified) 1
check "names the iPhone" has "$T/notified" "Unlock your iPhone"

(( failed )) && { print "\nSome checks failed."; exit 1 }
print "\nAll checks passed."
