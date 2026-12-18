#!/usr/bin/env bash
# Installs a pinned Periphery release (a universal macOS binary with its index store
# library), checked against the SHA-256 digest GitHub lists for its asset, and prints the
# directory that holds the periphery binary.
#
# Usage: scripts/ci/install-periphery.sh <directory>
set -euo pipefail

version="3.8.0"
sha256="07d4e286e31dd79164df39097e0b59f533c94badbe18158464a455ea88a166d7"
directory="${1:?usage: install-periphery.sh <directory>}"
archive="$directory/periphery.zip"

mkdir -p "$directory/periphery"
curl --fail --silent --show-error --location --proto '=https' --output "$archive" \
    "https://github.com/peripheryapp/periphery/releases/download/$version/periphery-$version.zip"
echo "$sha256  $archive" | shasum --algorithm 256 --check >&2
unzip -q -o "$archive" -d "$directory/periphery"
rm -f "$archive"
echo "$directory/periphery"
