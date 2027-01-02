#!/bin/bash
# Builds MicDrop for Mac into .build/apps: apps/mac/build.sh
#   apps/mac/build.sh --install    also puts it in Applications, in place of the one there
#   apps/mac/build.sh --testing    into .build/apps/testing, with the ways in that selftest.sh, pictures.sh and try-speech.sh
#                                  need. They build it and delete it again: any program could spend money through it.
# MICDROP_ID=com.yourname.micdrop.mac builds it with an ID of your own.
set -euo pipefail
cd "$(dirname "$0")"
[ $# -eq 0 ] || [ "$*" = "--install" ] || [ "$*" = "--testing" ] || { echo "usage: apps/mac/build.sh [--install | --testing]"; exit 2; }
ROOT="$(cd ../.. && pwd)"; NAME="MicDrop for Mac"; ID="${MICDROP_ID:-com.bivav.micdrop.mac}"
APP="$ROOT/.build/apps/$NAME.app"; DEST="/Applications/$NAME.app"; BUILD=(-c release)
[ "${1:-}" = "--testing" ] && { APP="$ROOT/.build/apps/testing/$NAME.app"; BUILD+=(--scratch-path .build/testing -Xswiftc -DMICDROP_TESTING); }

swift build "${BUILD[@]}" --product MicDropMac
BIN="$(swift build "${BUILD[@]}" --show-bin-path)/MicDropMac"
if [ "${1:-}" != "--testing" ] && grep -q MICDROP_SELFTEST "$BIN"; then echo "The code for tests is in the app that people use."; exit 1; fi

rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MicDropMac"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/"
# The app icon, the same document as on the iPhone: Assets.car has its glass, AppIcon.icns is for what can't show that.
xcrun actool "$ROOT/shared/design/AppIcon.icon" --compile "$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 26.0 --output-partial-info-plist /dev/null --errors --output-format human-readable-text >/dev/null
[ -s "$APP/Contents/Resources/Assets.car" ] && [ -s "$APP/Contents/Resources/AppIcon.icns" ] || { echo "The app icon wasn't made."; exit 1; }
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>MicDropMac</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$(cat "$ROOT/VERSION")</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>MicDrop listens after you press its key, and in text boxes when you turn that on, to type what you say.</string>
</dict></plist>
EOF
plutil -lint -s "$APP/Contents/Info.plist"

# The hardened runtime keeps the code of other programs out of the app, which holds the key, the microphone and Accessibility.
# With it, the microphone needs an entitlement.
# With a certificate the Mac remembers its permissions after the next build. Gives up on one after 20 s, so that a question
# of the Keychain can't block the build.
SIGN=(codesign --force --options runtime --entitlements Resources/MicDrop.entitlements --sign)
sign() { "${SIGN[@]}" "$1" "$APP" >/dev/null 2>&1 & local pid=$!
  for _ in $(seq 1 80); do kill -0 $pid 2>/dev/null || { wait $pid; return; }; sleep 0.25; done; kill $pid; return 1; }
SIGNED=""
for KIND in "Developer ID Application" "Apple Development"; do
  CERTIFICATE="$(security find-identity -v -p codesigning | grep "\"$KIND" | head -1 | awk '{print $2}' || true)"
  [ -n "$CERTIFICATE" ] && sign "$CERTIFICATE" && { SIGNED="$KIND"; break; }
done
[ -n "$SIGNED" ] || { "${SIGN[@]}" - "$APP" 2>/dev/null; SIGNED="no certificate: allow Accessibility again after every build"; }
codesign --verify --strict "$APP"
[[ "$(codesign -dv "$APP" 2>&1)" == *"(runtime)"* || "$(codesign -dv "$APP" 2>&1)" == *",runtime)"* ]] || { echo "The app is not protected by the hardened runtime."; exit 1; }
echo "Built $APP ($SIGNED)"
[ "${1:-}" = "--install" ] || exit 0

pkill -x MicDropMac 2>/dev/null || true
for _ in $(seq 1 40); do pgrep -x MicDropMac >/dev/null || break; sleep 0.25; done # or it can't be opened again yet
rm -rf "$DEST"; cp -R "$APP" "$DEST"
echo "Installed. Open it with: open \"$DEST\""
