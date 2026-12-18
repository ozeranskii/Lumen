#!/usr/bin/env bash
# Builds an example app of the Matter SDK and prints the path of the executable. A build
# that already exists is reused.
#
# Usage: scripts/emulators/build-matter-sdk.sh <SDK directory> [all-devices | ota-requestor]
#
# all-devices, the default, emulates Matter devices for testing; ota-requestor is a device
# that downloads firmware updates from an OTA provider, for testing Lumen's.
#
# The SDK is checked out at a pinned commit into <SDK directory>, with only the
# submodules macOS needs. The first build downloads about 6 GB and takes around ten
# minutes; later runs return at once. To update, change the commit.
#
# The commit is on master: the color temperature and extended color light device types
# came after the v1.6 release branch, and there is no later release yet.
set -euo pipefail

commit="d412545fa7212d8cdae58abbcec909b7610b609a"
usage="usage: build-matter-sdk.sh <SDK directory> [all-devices | ota-requestor]"
sdk="${1:?$usage}"
case "${2:-all-devices}" in
    all-devices) target="darwin-arm64-all-devices-no-ble" executable="all-devices-app" ;;
    ota-requestor) target="darwin-arm64-ota-requestor-no-ble" executable="chip-ota-requestor-app" ;;
    *) echo "$usage" >&2; exit 2 ;;
esac
app="$sdk/out/$target/$executable"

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
