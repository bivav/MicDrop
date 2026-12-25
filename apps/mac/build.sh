#!/bin/bash
# Builds MicDrop for Mac into .build/apps: apps/mac/build.sh
#   apps/mac/build.sh --install    also puts it in Applications, in place of the one there
# MICDROP_ID=com.yourname.micdrop.mac builds it with an ID of your own.
set -euo pipefail
cd "$(dirname "$0")"
[ $# -eq 0 ] || [ "$*" = "--install" ] || { echo "usage: apps/mac/build.sh [--install]"; exit 2; }
ROOT="$(cd ../.. && pwd)"; NAME="MicDrop for Mac"; ID="${MICDROP_ID:-com.bivav.micdrop.mac}"
APP="$ROOT/.build/apps/$NAME.app"; DEST="/Applications/$NAME.app"

swift build -c release --product MicDropMac
BIN="$(swift build -c release --show-bin-path)/MicDropMac"

rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MicDropMac"
cp Resources/AppIcon.icns "$ROOT/LICENSE" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>MicDropMac</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$(cat "$ROOT/VERSION")</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>MicDrop listens only after you press its key, to type what you say.</string>
</dict></plist>
EOF
plutil -lint -s "$APP/Contents/Info.plist"

# With a certificate the Mac remembers its permissions after the next build. Gives up on one after 20 s, so that a question
# of the Keychain can't block the build.
sign() { codesign --force --sign "$1" "$APP" >/dev/null 2>&1 & local pid=$!
  for _ in $(seq 1 80); do kill -0 $pid 2>/dev/null || { wait $pid; return; }; sleep 0.25; done; kill $pid; return 1; }
SIGNED=""
for KIND in "Developer ID Application" "Apple Development"; do
  CERTIFICATE="$(security find-identity -v -p codesigning | grep "\"$KIND" | head -1 | awk '{print $2}' || true)"
  [ -n "$CERTIFICATE" ] && sign "$CERTIFICATE" && { SIGNED="$KIND"; break; }
done
[ -n "$SIGNED" ] || { codesign --force --sign - "$APP" 2>/dev/null; SIGNED="no certificate: allow Accessibility again after every build"; }
codesign --verify --strict "$APP"
echo "Built $APP ($SIGNED)"
[ "${1:-}" = "--install" ] || exit 0

pkill -x MicDropMac 2>/dev/null || true
for _ in $(seq 1 40); do pgrep -x MicDropMac >/dev/null || break; sleep 0.25; done # or it can't be opened again yet
rm -rf "$DEST"; cp -R "$APP" "$DEST"
echo "Installed. Open it with: open \"$DEST\""
