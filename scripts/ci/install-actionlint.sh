#!/usr/bin/env bash
# Installs a pinned actionlint release for the runner's platform, checked against the
# SHA-256 digest GitHub lists for its asset, and prints the directory that holds the
# actionlint binary.
#
# Usage: scripts/ci/install-actionlint.sh <directory>
# To update, change the version and copy the four digests from the release's checksums file.
set -euo pipefail

version="1.7.12"
directory="${1:?usage: install-actionlint.sh <directory>}"

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
        target="darwin_arm64"
        sha256="aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f"
        ;;
    Darwin-x86_64)
        target="darwin_amd64"
        sha256="5b44c3bc2255115c9b69e30efc0fecdf498fdb63c5d58e17084fd5f16324c644"
        ;;
    Linux-x86_64)
        target="linux_amd64"
        sha256="8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8"
        ;;
    Linux-aarch64)
        target="linux_arm64"
        sha256="325e971b6ba9bfa504672e29be93c24981eeb1c07576d730e9f7c8805afff0c6"
        ;;
    *)
        echo "No pinned actionlint release for $(uname -s) $(uname -m)." >&2
        exit 1
        ;;
esac

archive="$directory/actionlint.tar.gz"
mkdir -p "$directory/actionlint"
curl --fail --silent --show-error --location --proto '=https' --output "$archive" \
    "https://github.com/rhysd/actionlint/releases/download/v$version/actionlint_${version}_$target.tar.gz"
echo "$sha256  $archive" | shasum --algorithm 256 --check >&2
tar -xzf "$archive" -C "$directory/actionlint" actionlint
rm -f "$archive"
echo "$directory/actionlint"
