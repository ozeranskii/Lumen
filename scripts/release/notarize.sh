#!/usr/bin/env bash
# Notarizes a signed disk image with an App Store Connect API key, staples the ticket, and
# checks that Gatekeeper accepts the image and the app inside it.
#
# Usage: scripts/release/notarize.sh <disk image>
# Environment:
#   APP_STORE_CONNECT_API_KEY     base64 of the AuthKey_<ID>.p8 file
#   APP_STORE_CONNECT_API_KEY_ID  the key ID
#   APP_STORE_CONNECT_ISSUER_ID   the issuer ID
#   RUNNER_TEMP                   scratch directory for the key file
set -euo pipefail

dmg="${1:?usage: notarize.sh <disk image>}"
: "${APP_STORE_CONNECT_API_KEY:?}" "${APP_STORE_CONNECT_API_KEY_ID:?}" "${APP_STORE_CONNECT_ISSUER_ID:?}"
: "${RUNNER_TEMP:?}"

key="$RUNNER_TEMP/AuthKey_$APP_STORE_CONNECT_API_KEY_ID.p8"
result="$RUNNER_TEMP/notarization.json"
trap 'rm -f "$key"' EXIT
(umask 077 && base64 --decode <<<"$APP_STORE_CONNECT_API_KEY" >"$key")
credentials=(--key "$key" --key-id "$APP_STORE_CONNECT_API_KEY_ID" --issuer "$APP_STORE_CONNECT_ISSUER_ID")

xcrun notarytool submit "$dmg" "${credentials[@]}" --wait --timeout 1h --output-format json >"$result"
status="$(plutil -extract status raw -o - "$result")"
submission="$(plutil -extract id raw -o - "$result")"
echo "Notarization $submission: $status"
if [ "$status" != "Accepted" ]; then
    # The log names every file and the reason it was rejected.
    xcrun notarytool log "$submission" "${credentials[@]}" || true
    exit 1
fi

xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"

mount="$(mktemp -d)"
hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$mount" >/dev/null
trap 'hdiutil detach "$mount" -quiet || true; rm -f "$key"' EXIT
spctl --assess --type execute --verbose=2 "$mount/Lumen.app"
