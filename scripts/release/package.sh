#!/usr/bin/env bash
# Packages a signed Lumen.app into a signed disk image, zips its debug symbols, and writes
# SHA-256 checksums for both.
#
# Usage: scripts/release/package.sh <build directory> <version>
#   <build directory> is build.sh's output: export/Lumen.app and Lumen.xcarchive.
# Environment:
#   SIGNING_IDENTITY  optional; the identity that signs the disk image. Defaults to
#                     "Developer ID Application", which matches the one in the keychain.
# Writes Lumen-<version>.dmg, Lumen-<version>-dSYMs.zip and SHA256SUMS to <build directory>/dist.
set -euo pipefail

build="${1:?usage: package.sh <build directory> <version>}"
version="${2:?usage: package.sh <build directory> <version>}"
identity="${SIGNING_IDENTITY:-Developer ID Application}"
app="$build/export/Lumen.app"
dist="$build/dist"
staging="$build/dmg"
dmg="$dist/Lumen-$version.dmg"
symbols="$dist/Lumen-$version-dSYMs.zip"

[ -d "$app" ] || { echo "$app doesn't exist; run build.sh first." >&2; exit 1; }
rm -rf "$staging" "$dist"
mkdir -p "$staging" "$dist"

# The window shows the app next to a link to /Applications, the usual drag-to-install layout.
ditto "$app" "$staging/Lumen.app"
ln -s /Applications "$staging/Applications"
hdiutil create -volname "Lumen $version" -srcfolder "$staging" -fs APFS -format ULFO -ov "$dmg" >/dev/null
rm -rf "$staging"
codesign --sign "$identity" --timestamp "$dmg"
codesign --verify --strict --verbose=2 "$dmg"

if [ -d "$build/Lumen.xcarchive/dSYMs" ]; then
    ditto -c -k --keepParent "$build/Lumen.xcarchive/dSYMs" "$symbols"
fi

# Verify a download with: shasum --algorithm 256 --check SHA256SUMS --ignore-missing
(
    cd "$dist"
    shopt -s nullglob
    files=(*.dmg *.zip)
    shasum --algorithm 256 -- "${files[@]}" >SHA256SUMS
)
cat "$dist/SHA256SUMS"
