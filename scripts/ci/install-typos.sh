#!/usr/bin/env bash
# Installs a pinned typos release for the runner's platform, checked against the SHA-256
# digest GitHub lists for its asset, and prints the directory that holds the typos binary.
#
# Usage: scripts/ci/install-typos.sh <directory>
# To update, change the version and copy the four digests from the release's assets.
set -euo pipefail

version="1.53.0"
directory="${1:?usage: install-typos.sh <directory>}"

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
        target="aarch64-apple-darwin"
        sha256="a4877e9ec7062dcd4115a65184c31452dbdc59f06e42c81e13a2230710d92717"
        ;;
    Darwin-x86_64)
        target="x86_64-apple-darwin"
        sha256="5324d78ad8e0ee0579e515fdfb473c5730b5c76ebbc3da99832f5c48bd08e3b2"
        ;;
    Linux-x86_64)
        target="x86_64-unknown-linux-musl"
        sha256="e9f7ad767336661a22b4977e929bdb8fef3d3d1ddb630e0cace651058e762681"
        ;;
    Linux-aarch64)
        target="aarch64-unknown-linux-musl"
        sha256="836dc050ba38f728ec8ed35ecb6d47d2959a8a6a9f22003c2dac0e08e605f7e6"
        ;;
    *)
        echo "No pinned typos release for $(uname -s) $(uname -m)." >&2
        exit 1
        ;;
esac

archive="$directory/typos.tar.gz"
mkdir -p "$directory/typos"
curl --fail --silent --show-error --location --proto '=https' --output "$archive" \
    "https://github.com/crate-ci/typos/releases/download/v$version/typos-v$version-$target.tar.gz"
echo "$sha256  $archive" | shasum --algorithm 256 --check >&2
tar -xzf "$archive" -C "$directory/typos" ./typos
rm -f "$archive"
echo "$directory/typos"
