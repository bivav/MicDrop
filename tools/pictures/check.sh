#!/bin/zsh
# Draws an app's scenes and compares them with the approved ones: tools/pictures/check.sh ios|android [serial]
# Every system version draws a little differently, so the approved ones are kept for each: shared/pictures/<app>-<version>.
# With --approve after the app, the new ones become the approved ones. Look at them first.
set -euo pipefail
app=${1:?usage: check.sh ios|android [--approve] [serial]}; shift
approve=0; [[ ${1:-} == --approve ]] && { approve=1; shift; }
root=${0:A:h:h:h}
new=$root/.build/pictures/$app${1:+-$1}; mkdir -p "$new"
said=$("$root/tools/pictures/$app.sh" "$new" "$@") || { print -r -- "$said"; exit 1; }
print -r -- "$said"
[[ $said =~ 'from (iOS|Android) ([0-9]+)' ]] || { echo "Which version drew them?"; exit 1; }
approved=$root/shared/pictures/$app-$match[2]

if (( approve )); then
    mkdir -p "$approved"; rm -f "$approved"/*.png(N); cp "$new"/*.png "$approved"/
    echo "Approved: $approved"
elif [[ -d $approved ]]; then
    python3 -I "$root/tools/pictures/compare.py" "$approved" "$new" --differences "$new-differences"
else
    echo "There are no approved pictures for this version. Look at the new ones, then run it again with --approve."
fi
# Where side-by-side.py looks for the ones just drawn.
if [[ $new != $root/.build/pictures/$app && -d $approved ]]; then
    mkdir -p "$root/.build/pictures/$app"; cp "$new"/*.png "$root/.build/pictures/$app/"
fi
