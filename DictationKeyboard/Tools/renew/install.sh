#!/bin/zsh
# Turns the hourly renewal check on: install.sh <device UDID>   (UDID: xcrun devicectl list devices)
# Turns it off again:                install.sh --off
set -euo pipefail
label=com.bivav.micdrop.renew
plist=~/Library/LaunchAgents/$label.plist
launchctl bootout "gui/$UID/$label" 2>/dev/null || true
if [[ ${1:?usage: install.sh <device UDID> | --off} == --off ]]; then rm -f "$plist"; echo "Off."; exit; fi
rm -f "$plist"
plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert ProgramArguments -json '[]' "$plist"
for arg in /bin/zsh "${0:A:h}/renew.sh" "$1"; do plutil -insert ProgramArguments -string "$arg" -append "$plist"; done
plutil -insert StartInterval -integer 3600 "$plist"
plutil -insert RunAtLoad -bool true "$plist"
plutil -insert ProcessType -string Background "$plist"
launchctl bootstrap "gui/$UID" "$plist"
echo "On. Log: ~/Library/Logs/MicDrop-renew.log"
