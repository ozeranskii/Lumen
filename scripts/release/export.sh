#!/usr/bin/env bash
# Exports an archive from archive.sh for one distribution channel, and verifies what it
# produced: the signing certificate, the hardened runtime, the entitlements, the embedded
# provisioning profile and the arm64e slice of every bundle, and for the Mac App Store
# the installer package's signature.
#
# Usage: scripts/release/export.sh <build directory>
#   <build directory> is archive.sh's output, which holds Lumen.xcarchive.
# Environment:
#   EXPORT_OPTIONS  the export options plist; install-signing.sh writes it. Its method
#                   picks the channel: developer-id or app-store-connect.
# Writes <build directory>/export/Lumen.app for developer-id, which package.sh turns into
# a disk image, and <build directory>/app-store/Lumen.pkg for app-store-connect, so one
# archive can be exported for both. The export always stays local; upload.sh sends a Mac
# App Store build to App Store Connect.
set -euo pipefail

build="${1:?usage: export.sh <build directory>}"
: "${EXPORT_OPTIONS:?}"
build="$(cd "$build" && pwd)"
archive="$build/Lumen.xcarchive"
[ -d "$archive" ] || { echo "$archive doesn't exist; run archive.sh first." >&2; exit 1; }

option() { /usr/libexec/PlistBuddy -c "Print :$1" "$EXPORT_OPTIONS" 2>/dev/null; }
method="$(option method)"
style="$(option signingStyle || echo automatic)"
# The certificate's common name starts with the selector: "Apple Distribution: Name (TEAM)".
certificate="$(option signingCertificate || true)"
case "$method" in
    developer-id) export_path="$build/export" ;;
    app-store-connect) export_path="$build/app-store" ;;
    *) echo "Export method \"$method\" isn't developer-id or app-store-connect." >&2; exit 1 ;;
esac

# The export options may say upload; this script only ever writes files, so verification
# happens before anything leaves the machine.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
plutil -convert xml1 -o "$work/ExportOptions.plist" "$EXPORT_OPTIONS"
plutil -replace destination -string export "$work/ExportOptions.plist"

options=()
# Automatic signing makes or downloads the distribution certificate and profiles with the
# Xcode account, which it may reach only with this flag.
[ "$style" = automatic ] && options+=(-allowProvisioningUpdates)

rm -rf "$export_path"
xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$work/ExportOptions.plist" \
    -exportPath "$export_path" \
    -quiet \
    ${options[@]+"${options[@]}"}

if [ "$method" = app-store-connect ]; then
    # A Mac App Store build is an installer package signed with the Mac Installer
    # Distribution certificate, whose common name starts with "3rd Party Mac Developer
    # Installer" or "Mac Installer Distribution".
    package="$export_path/Lumen.pkg"
    [ -f "$package" ] || { echo "The export has no Lumen.pkg." >&2; exit 1; }
    signature="$(pkgutil --check-signature "$package")" ||
        { echo "$package isn't signed: $signature" >&2; exit 1; }
    grep -qE "(3rd Party Mac Developer Installer|Mac Installer Distribution): " <<<"$signature" ||
        { echo "$package isn't signed with a Mac Installer Distribution certificate:" >&2; echo "$signature" >&2; exit 1; }
    echo "Verified $(basename "$package")."
    pkgutil --expand-full "$package" "$work/package"
    app="$(find "$work/package" -name Lumen.app -type d -prune -print -quit)"
    [ -n "$app" ] || { echo "$package holds no Lumen.app." >&2; exit 1; }
    # Mac App Store apps update through the App Store only (App Review Guidelines 2.4.5),
    # so a build for it mustn't carry Sparkle.
    [ ! -e "$app/Contents/Frameworks/Sparkle.framework" ] ||
        { echo "$package includes Sparkle, which the Mac App Store doesn't allow." >&2; exit 1; }
else
    app="$export_path/Lumen.app"
fi

codesign --verify --deep --strict --verbose=2 "$app"

# Every signed bundle inside the app, innermost first, then the app itself.
while IFS= read -r -d '' bundle; do
    details="$(codesign --display --verbose=2 "$bundle" 2>&1)"
    if [ "$style" = manual ] && ! grep -q "^Authority=$certificate" <<<"$details"; then
        echo "$bundle isn't signed with a \"$certificate\" certificate." >&2
        exit 1
    fi
    grep -q "flags=.*runtime" <<<"$details" ||
        { echo "$bundle isn't signed with the hardened runtime." >&2; exit 1; }
    entitlements="$(codesign --display --entitlements - --xml "$bundle" 2>/dev/null || true)"
    if grep -q "com.apple.security.get-task-allow" <<<"$entitlements"; then
        echo "$bundle has the get-task-allow entitlement, which notarization and App Review reject." >&2
        exit 1
    fi
    # Sparkle's Updater.app, inside its framework, is Sparkle's own: it has neither Lumen's
    # entitlements nor a profile, and needs neither.
    if [[ "$bundle" != "$app/Contents/Frameworks/"* ]]; then
        grep -q "com.apple.security.hardened-process" <<<"$entitlements" ||
            { echo "$bundle isn't signed with the Enhanced Security entitlements." >&2; exit 1; }
        # The keychain access group and the App Group need the profile at launch.
        [ -f "$bundle/Contents/embedded.provisionprofile" ] ||
            { echo "$bundle has no embedded provisioning profile." >&2; exit 1; }
    fi
    executable="$bundle/Contents/MacOS/$(defaults read "$bundle/Contents/Info" CFBundleExecutable)"
    [[ " $(lipo -archs "$executable") " == *" arm64e "* ]] ||
        { echo "$bundle has no arm64e slice for pointer authentication." >&2; exit 1; }
    echo "Verified $(basename "$bundle")."
done < <(find "$app" \( -name '*.app' -o -name '*.appex' \) -print0 | sort -rz)
