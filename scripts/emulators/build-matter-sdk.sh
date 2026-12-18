#!/usr/bin/env bash
# Builds the Matter SDK's all-devices-app, which emulates Matter devices for testing, and
# prints the path of the executable. A build that already exists is reused.
#
# Usage: scripts/emulators/build-matter-sdk.sh <SDK directory>
#
# The SDK is checked out at a pinned commit into <SDK directory>, with only the
# submodules macOS needs. The first build downloads about 6 GB and takes around ten
# minutes; later runs return at once. To update, change the commit.
#
# The commit is on master: the color temperature and extended color light device types
# came after the v1.6 release branch, and there is no later release yet.
set -euo pipefail

commit="d412545fa7212d8cdae58abbcec909b7610b609a"
target="darwin-arm64-all-devices-no-ble"
sdk="${1:?usage: build-matter-sdk.sh <SDK directory>}"
app="$sdk/out/$target/all-devices-app"

if [[ -x "$app" && "$(git -C "$sdk" rev-parse HEAD)" == "$commit" ]]; then
    echo "$app"
    exit 0
fi

if [[ ! -d "$sdk/.git" ]]; then
    mkdir -p "$(dirname "$sdk")"
    git init --quiet "$sdk"
    git -C "$sdk" remote add origin https://github.com/project-chip/connectedhomeip.git
fi
if [[ "$(git -C "$sdk" rev-parse HEAD 2>/dev/null)" != "$commit" ]]; then
    git -C "$sdk" fetch --quiet --depth 1 origin "$commit" >&2
    git -C "$sdk" checkout --quiet --force "$commit" >&2
fi

cd "$sdk"
python3 scripts/checkout_submodules.py --shallow --platform darwin >&2
# bootstrap.sh sets up the SDK's pinned toolchain; it reads unset variables.
set +u
# shellcheck disable=SC1091
source scripts/bootstrap.sh -p all,darwin >&2
set -u
./scripts/build/build_examples.py --target "$target" build >&2
echo "$app"
