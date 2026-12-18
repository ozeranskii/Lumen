#!/usr/bin/env bash
# Installs a pinned XcodeGen release, checked against the SHA-256 digest GitHub lists for
# its asset, and prints the directory that holds the xcodegen binary.
#
# Usage: scripts/ci/install-xcodegen.sh <directory>
set -euo pipefail

version="2.49.1"
sha256="85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b"
directory="${1:?usage: install-xcodegen.sh <directory>}"
archive="$directory/xcodegen.zip"

mkdir -p "$directory"
curl --fail --silent --show-error --location --proto '=https' --output "$archive" \
    "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"
echo "$sha256  $archive" | shasum --algorithm 256 --check >&2
unzip -q -o "$archive" -d "$directory"
rm -f "$archive"
echo "$directory/xcodegen/bin"
