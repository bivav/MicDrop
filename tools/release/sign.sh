#!/usr/bin/env bash
# Signs an APK: sign.sh <unsigned.apk> <signed.apk>
# Needs KEYSTORE_BASE64 (a PKCS12 keystore) and KEYSTORE_PASSWORD. Refuses a key whose certificate isn't the one in
# apps/android/certificate.sha256: phones only accept updates that are signed with the same key.
set -euo pipefail
unsigned=${1:?usage: sign.sh <unsigned.apk> <signed.apk>}; signed=${2:?usage: sign.sh <unsigned.apk> <signed.apk>}
: "${KEYSTORE_BASE64:?is not set}" "${KEYSTORE_PASSWORD:?is not set}"
root=$(cd "$(dirname "$0")/../.." && pwd)
certificate=${CERTIFICATE_FILE:-$root/apps/android/certificate.sha256}
[[ -s $certificate ]] || { echo "There is no $certificate yet. See docs/releasing.md." >&2; exit 1; }

sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
tools=$sdk/build-tools/$(ls "$sdk/build-tools" | grep -E '^[0-9.]+$' | sort -V | tail -1)
umask 077
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
printf %s "$KEYSTORE_BASE64" | base64 --decode > "$work/key"

"$tools/zipalign" -f -P 16 4 "$unsigned" "$work/app.apk"
"$tools/apksigner" sign --ks "$work/key" --ks-pass env:KEYSTORE_PASSWORD --out "$work/signed.apk" "$work/app.apk"
found=$("$tools/apksigner" verify --print-certs "$work/signed.apk" | sed -n 's/^.*certificate SHA-256 digest: //p' | sort -u)
if [[ $found != "$(tr -d '[:space:]' < "$certificate")" ]]; then
    echo "This is not MicDrop's signing key." >&2
    exit 1
fi
install -m 644 "$work/signed.apk" "$signed"
echo "Signed $signed"
