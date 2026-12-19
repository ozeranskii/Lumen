#!/usr/bin/env bash
# Archives Lumen in the Release configuration, exports it signed for Developer ID, and
# verifies the signature, the hardened runtime and the entitlements of every bundle:
# archive.sh, then export.sh, which the Mac App Store workflow also uses.
#
# Usage: scripts/release/build.sh <output directory>
# Environment:
#   EXPORT_OPTIONS  the Developer ID export options plist; install-signing.sh writes it
#   SOURCE_DIR      optional; the checkout to build, if not this script's own
#   CODE_SIGN_STYLE optional; see archive.sh
# Writes the exported app to <output>/export/Lumen.app and the archive to <output>/Lumen.xcarchive.
set -euo pipefail

output="${1:?usage: build.sh <output directory>}"
: "${EXPORT_OPTIONS:?}"
scripts="$(cd "$(dirname "$0")" && pwd)"

"$scripts/archive.sh" "$output"
"$scripts/export.sh" "$output"
