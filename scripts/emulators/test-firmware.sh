#!/usr/bin/env bash
# Starts the Matter SDK's OTA Requestor example with a test firmware image beside it, runs
# a command, then stops the device. The command finds the device's setup code in
# LUMEN_EMULATOR_OTA_REQUESTOR, the image in LUMEN_TEST_FIRMWARE, and the SDK's test
# attestation certificates as start.sh exports them.
#
# Usage: scripts/emulators/test-firmware.sh <chip-ota-requestor-app> <state directory> -- <command...>
#
# The image is for the example's test vendor and product, with a version above any the
# example runs. Once the device has it, the example does what a device does to install
# it: moves the image's payload to /tmp/ota.update and stops, as a real device restarts.
# After the command, the script checks that the payload arrived whole.
set -euo pipefail

usage="usage: test-firmware.sh <chip-ota-requestor-app> <state directory> -- <command...>"
app="${1:?$usage}"
state="${2:?$usage}"
shift 2
[[ "${1:-}" == "--" && $# -gt 1 ]] || { echo "$usage" >&2; exit 2; }
shift
sdk="$(cd "$(dirname "$app")/../.." && pwd)"
installed="/tmp/ota.update"

# Every run starts as a new device, with no fabric and no earlier download.
rm -rf "$state"
mkdir -p "$state"
printf 'Lumen test firmware\n' >"$state/payload.bin"
python3 -I "$sdk/src/app/ota_image_tool.py" create --vendor-id 0xFFF1 --product-id 0x8001 \
    --version 9999 --version-str "9999.0" --digest-algorithm sha256 \
    "$state/payload.bin" "$state/update.ota"

[[ -e "$installed" ]] && had_installed=true || had_installed=false
pid=""
stop() {
    [[ -n "$pid" ]] && kill "$pid" 2>/dev/null || true
    # The installed image is this run's, unless a file was there before it.
    [[ "$had_installed" == false ]] && rm -f "$installed"
    return 0
}
trap stop EXIT

# Advertised on the loopback interface only, as start.sh does for the other devices. The
# example only downloads an image unless it is told to install it too, as devices do.
"$app" --secured-device-port 5560 --discriminator 1280 --interface-id 1 --KVS "$state/kvs" \
    --otaDownloadPath "$state/download.ota" --autoApplyImage >"$state/ota-requestor.log" 2>&1 &
pid="$!"

code=""
for _ in {1..50}; do
    code="$(sed -n 's/.*Manual pairing code: \[\([0-9]*\)\].*/\1/p' "$state/ota-requestor.log" | head -1)"
    [[ -n "$code" ]] && break
    sleep 0.2
done
[[ -n "$code" ]] || { echo "The OTA Requestor didn't start; see $state/ota-requestor.log" >&2; exit 1; }
export LUMEN_EMULATOR_OTA_REQUESTOR="$code" LUMEN_TEST_FIRMWARE="$state/update.ota"
# shellcheck source=scripts/emulators/development-attestation.sh
source "$(dirname "$0")/development-attestation.sh" "$sdk"

"$@"

for _ in {1..50}; do
    [[ -e "$installed" ]] && break
    sleep 0.2
done
if [[ "$had_installed" == false ]] && ! cmp -s "$state/payload.bin" "$installed"; then
    echo "The device didn't install the test image's payload; see $state/ota-requestor.log" >&2
    exit 1
fi
echo "The device installed the test image's payload."
