#!/bin/sh
# Says which commit the files are from, such as 59a1c81, with a + when they were changed since. Says nothing when that
# can't be known. The apps are built with it, and show it at the end of Settings.
root=$(cd "$(dirname "$0")/../.." && pwd -P) || exit 0
# Git fills this in when it exports the files (see .gitattributes), which leaves its own folder out. The renewal on the
# iPhone builds from such a copy.
exported='$Format:%h$'
case $exported in
    '$'*) ;;
    *) printf '%.7s\n' "$exported"; exit 0 ;;
esac
git() { command git --no-optional-locks -C "$root" "$@" 2>/dev/null; }
[ "$(git rev-parse --show-toplevel)" = "$root" ] || exit 0 # a copy inside another repository
commit=$(git rev-parse --verify HEAD) || exit 0
[ -z "$(git status --porcelain)" ] || changed=+
printf '%.7s%s\n' "$commit" "${changed:-}"
