#!/usr/bin/env bash
# Uploads an archive from archive.sh to App Store Connect, signed for the Mac App Store,
# where it's processed for TestFlight and App Review. Run export.sh with the same export
# options first: it verifies the package that this upload signs the same way.
#
# Usage: scripts/release/upload.sh <build directory>
#   <build directory> is archive.sh's output, which holds Lumen.xcarchive.
# Environment:
#   EXPORT_OPTIONS                the app-store-connect export options; install-signing.sh writes them
#   APP_STORE_CONNECT_API_KEY     base64 of the AuthKey_<ID>.p8 file
#   APP_STORE_CONNECT_API_KEY_ID  the key ID
#   APP_STORE_CONNECT_ISSUER_ID   the issuer ID
#   RUNNER_TEMP                   scratch directory for the key file
set -euo pipefail

build="${1:?usage: upload.sh <build directory>}"
: "${EXPORT_OPTIONS:?}" "${APP_STORE_CONNECT_API_KEY:?}" "${APP_STORE_CONNECT_API_KEY_ID:?}"
: "${APP_STORE_CONNECT_ISSUER_ID:?}" "${RUNNER_TEMP:?}"
build="$(cd "$build" && pwd)"
archive="$build/Lumen.xcarchive"
[ -d "$archive" ] || { echo "$archive doesn't exist; run archive.sh first." >&2; exit 1; }

method="$(/usr/libexec/PlistBuddy -c "Print :method" "$EXPORT_OPTIONS")"
[ "$method" = app-store-connect ] ||
    { echo "Only app-store-connect exports upload to App Store Connect, not $method." >&2; exit 1; }
# App Store Connect rejects a package whose files carry the quarantine attribute, which
# files downloaded or copied from a download keep. Archives built on the runner have none.
if [ -n "$(find "$archive" -xattrname com.apple.quarantine -print -quit)" ]; then
    echo "$archive has quarantined files; App Store Connect would reject them." >&2
    exit 1
fi

key="$RUNNER_TEMP/AuthKey_$APP_STORE_CONNECT_API_KEY_ID.p8"
options="$RUNNER_TEMP/ExportOptions-upload.plist"
trap 'rm -f "$key" "$options"' EXIT
(umask 077 && base64 --decode <<<"$APP_STORE_CONNECT_API_KEY" >"$key")
plutil -convert xml1 -o "$options" "$EXPORT_OPTIONS"
plutil -replace destination -string upload "$options"

# xcodebuild signs in to App Store Connect with the API key only when it may contact
# Apple's servers. With manual signing, the flag otherwise lets it only download missing
# or updated copies of the profiles that the export options name.
xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$options" \
    -exportPath "$build/upload" \
    -allowProvisioningUpdates \
    -authenticationKeyPath "$key" \
    -authenticationKeyID "$APP_STORE_CONNECT_API_KEY_ID" \
    -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID"

version="$(/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleShortVersionString" "$archive/Info.plist")"
number="$(/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleVersion" "$archive/Info.plist")"
echo "Uploaded Lumen $version ($number) to App Store Connect; it appears in TestFlight once processed."
