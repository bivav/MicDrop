#!/bin/sh
# Xcode Cloud runs this after cloning: signs with the team the workflow belongs to.
set -eu
cd "$(dirname "$0")/.."
echo "DEVELOPMENT_TEAM = ${CI_TEAM_ID:?CI_TEAM_ID is set by Xcode Cloud}" > Local.xcconfig
