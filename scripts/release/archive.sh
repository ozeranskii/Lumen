#!/usr/bin/env bash
# Archives Lumen in the Release configuration, signed with the identity and profiles that
# install-signing.sh set up. One archive can be exported for each distribution channel
# with export.sh, which re-signs it for that channel.
#
# Usage: scripts/release/archive.sh <output directory> [build setting=value...]
#   Extra build settings go to xcodebuild, such as CODE_SIGNING_ALLOWED=NO to check the
#   archive step without a signing identity.
# Environment:
#   SCHEME          optional; Lumen, the Developer ID build, by default, or LumenAppStore,
#                   the Mac App Store variant without Sparkle (project.yml)
#   SOURCE_DIR      optional; the checkout to build, if not this script's own
#   DERIVED_DATA    optional; xcodebuild's derived data directory, if not its default
#   CODE_SIGN_STYLE optional; Manual by default. project.yml sets Automatic at the project
#                   level, which wins over xcconfig files, so only an override switches it.
#                   Automatic also lets xcodebuild fetch profiles with the Xcode account.
# Writes the archive to <output>/Lumen.xcarchive.
# The build number (CFBundleVersion) is the number of commits up to the built one, so it
# grows with every release; the checkout must have the full history.
set -euo pipefail

output="${1:?usage: archive.sh <output directory> [build setting=value...]}"
shift
source_dir="${SOURCE_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
output="$(mkdir -p "$output" && cd "$output" && pwd)"
archive="$output/Lumen.xcarchive"
style="${CODE_SIGN_STYLE:-Manual}"
scheme="${SCHEME:-Lumen}"

options=()
[ -n "${DERIVED_DATA:-}" ] && options+=(-derivedDataPath "$DERIVED_DATA")
# Automatic signing creates or downloads profiles only when it may reach Apple's servers.
[ "$style" = Automatic ] && options+=(-allowProvisioningUpdates)

cd "$source_dir"
[ "$(git rev-parse --is-shallow-repository)" = false ] ||
    { echo "The checkout is shallow; the build number needs the full history." >&2; exit 1; }
build_number="$(git rev-list --count HEAD)"
xcodegen generate --quiet
rm -rf "$archive"
# Pointer authentication (the arm64e slice) is on the command line, not in project.yml,
# so that it reaches the LumenKit package too; see project.yml.
xcodebuild archive \
    -project Lumen.xcodeproj \
    -scheme "$scheme" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$archive" \
    -quiet \
    ${options[@]+"${options[@]}"} \
    CURRENT_PROJECT_VERSION="$build_number" \
    ENABLE_POINTER_AUTHENTICATION=YES \
    CODE_SIGN_STYLE="$style" \
    "$@"
echo "Archived $scheme build $build_number to $archive."
