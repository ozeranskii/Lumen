#!/usr/bin/env bash
# Installs a pinned just release for the runner's platform, checked against the SHA-256
# digest GitHub lists for its asset, and prints the directory that holds the just binary.
#
# Usage: scripts/ci/install-just.sh <directory>
# To update, change the version and copy the four digests from the release's SHA256SUMS.
set -euo pipefail

version="1.59.0"
directory="${1:?usage: install-just.sh <directory>}"

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
        target="aarch64-apple-darwin"
        sha256="6574cea774ed4cae12e24b6aa11857de33e80dab4667cf628fd5840df96a2a9d"
        ;;
    Darwin-x86_64)
        target="x86_64-apple-darwin"
        sha256="036ead9df9bc31dbae9934ae3b4236ed124d0bafcffd33439460ae084d5c9cb7"
        ;;
    Linux-x86_64)
        target="x86_64-unknown-linux-musl"
        sha256="409044617b6f06517c1035e55ca38c8c856ff8b650e41bc2aa1ef82d5903a23e"
        ;;
    Linux-aarch64)
        target="aarch64-unknown-linux-musl"
        sha256="23871b1702bfd550fb5f901778fd4290ecf2ee034a45a889fbe96d89b188086d"
        ;;
    *)
        echo "No pinned just release for $(uname -s) $(uname -m)." >&2
        exit 1
        ;;
esac

archive="$directory/just.tar.gz"
mkdir -p "$directory/just"
curl --fail --silent --show-error --location --proto '=https' --output "$archive" \
    "https://github.com/casey/just/releases/download/$version/just-$version-$target.tar.gz"
echo "$sha256  $archive" | shasum --algorithm 256 --check >&2
tar -xzf "$archive" -C "$directory/just" just
rm -f "$archive"
echo "$directory/just"
