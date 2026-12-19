#!/usr/bin/env bash
# Archives Lumen in the Release configuration, exports it signed for Developer ID, and
# verifies the signature, the hardened runtime and the entitlements of every bundle.
#
# Usage: scripts/release/build.sh <output directory>
# Environment:
#   EXPORT_OPTIONS  the export options plist; install-signing.sh writes it
#   SOURCE_DIR      optional; the checkout to build, if not this script's own
#   CODE_SIGN_STYLE optional; Manual by default. project.yml sets Automatic at the project
#                   level, which wins over xcconfig files, so only an override switches it.
# Writes the exported app to <output>/export/Lumen.app and the archive to <output>/Lumen.xcarchive.
# The build number (CFBundleVersion) is the number of commits up to the built one, so it
# grows with every release; the checkout must have the full history.
set -euo pipefail

output="${1:?usage: build.sh <output directory>}"
: "${EXPORT_OPTIONS:?}"
source_dir="${SOURCE_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
output="$(mkdir -p "$output" && cd "$output" && pwd)"
archive="$output/Lumen.xcarchive"

cd "$source_dir"
[ "$(git rev-parse --is-shallow-repository)" = false ] ||
    { echo "The checkout is shallow; the build number needs the full history." >&2; exit 1; }
build_number="$(git rev-list --count HEAD)"
xcodegen generate --quiet
xcodebuild archive \
    -project Lumen.xcodeproj \
    -scheme Lumen \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$archive" \
    -quiet \
    CURRENT_PROJECT_VERSION="$build_number" \
    ENABLE_POINTER_AUTHENTICATION=YES \
    CODE_SIGN_STYLE="${CODE_SIGN_STYLE:-Manual}"
xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    -exportPath "$output/export" \
    -quiet

app="$output/export/Lumen.app"
codesign --verify --deep --strict --verbose=2 "$app"

# Every signed bundle inside the app, innermost first, then the app itself.
while IFS= read -r -d '' bundle; do
    details="$(codesign --display --verbose=2 "$bundle" 2>&1)"
    grep -q "flags=.*runtime" <<<"$details" ||
        { echo "$bundle isn't signed with the hardened runtime." >&2; exit 1; }
    entitlements="$(codesign --display --entitlements - --xml "$bundle" 2>/dev/null || true)"
    if grep -q "com.apple.security.get-task-allow" <<<"$entitlements"; then
        echo "$bundle has the get-task-allow entitlement, which notarization rejects." >&2
        exit 1
    fi
    grep -q "com.apple.security.hardened-process" <<<"$entitlements" ||
        { echo "$bundle isn't signed with the Enhanced Security entitlements." >&2; exit 1; }
    executable="$bundle/Contents/MacOS/$(defaults read "$bundle/Contents/Info" CFBundleExecutable)"
    [[ " $(lipo -archs "$executable") " == *" arm64e "* ]] ||
        { echo "$bundle has no arm64e slice for pointer authentication." >&2; exit 1; }
    echo "Verified $(basename "$bundle")."
done < <(find "$app" \( -name '*.app' -o -name '*.appex' \) -print0 | sort -rz)
