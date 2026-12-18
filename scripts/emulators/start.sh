#!/usr/bin/env bash
# Starts one emulated Matter device of each class Lumen supports, opens a build of Lumen
# that trusts their test attestation certificates, and stops the devices on exit.
#
# Usage: scripts/emulators/start.sh <all-devices-app> <state directory> <Lumen.app> [--reset]
#
# Each device keeps its fabric and state in <state directory>, so a device added to Lumen
# stays added across runs; --reset forgets them all.
set -euo pipefail

app="${1:?usage: start.sh <all-devices-app> <state directory> <Lumen.app> [--reset]}"
state="${2:?}"
lumen="${3:?}"
sdk="$(cd "$(dirname "$app")/../.." && pwd)"

# Device type, UDP port and setup discriminator; the passcode is the SDK's test default.
# A manual setup code carries only a discriminator's top four bits, so they differ there.
devices=(
    "on-off-plug-in-unit 5541 3840"
    "on-off-light 5542 3584"
    "dimmable-light 5543 3328"
    "color-temperature-light 5544 3072"
    "extended-color-light 5545 2816"
)

if [[ "${4:-}" == "--reset" ]]; then
    rm -rf "$state"
fi
mkdir -p "$state"

pids=()
stop() {
    [[ ${#pids[@]} -gt 0 ]] && kill "${pids[@]}" 2>/dev/null || true
}
trap stop EXIT

for device in "${devices[@]}"; do
    read -r type port discriminator <<<"$device"
    # Advertise on the loopback interface only, which is lo0, always interface 1: the
    # devices are reachable from this Mac alone, and the firewall, which doesn't filter
    # loopback, never stands between them and Lumen.
    "$app" --device "$type:1" --port "$port" --discriminator "$discriminator" \
        --interface-id 1 --KVS "$state/$type.kvs" >"$state/$type.log" 2>&1 &
    pids+=("$!")
done

# The devices log their manual pairing codes once they are ready to be commissioned.
printf '\n%-26s %s\n' "Device" "Setup code"
for device in "${devices[@]}"; do
    read -r type _ _ <<<"$device"
    code=""
    for _ in {1..50}; do
        code="$(sed -n 's/.*Manual pairing code: \[\([0-9]*\)\].*/\1/p' "$state/$type.log" | head -1)"
        [[ -n "$code" ]] && break
        sleep 0.2
    done
    printf '%-26s %s\n' "$type" "${code:-see $state/$type.log}"
done

# Base64 DER, as DevelopmentAttestation reads them, in a property list array: base64
# has characters that only a quoted string may hold. A PEM body is the DER in base64.
der() { printf '"%s"' "$(base64 -i "$1" | tr -d '\n')"; }
pem() { printf '"%s"' "$(sed '/-----/d' "$1" | tr -d '\n')"; }
roots="($(der "$sdk/credentials/development/paa-root-certs/Chip-Test-PAA-FFF1-Cert.der"),$(der "$sdk/credentials/development/paa-root-certs/Chip-Test-PAA-NoVID-Cert.der"))"
signers="($(pem "$sdk/credentials/test/certification-declaration/Chip-Test-CD-Signing-Cert.pem"))"

open -n -a "$lumen" --args -LumenDevelopmentPAARoots "$roots" -LumenDevelopmentCDSigners "$signers"

echo
echo "Add each device in Lumen with File > Add Light from Another App and its setup code."
echo "Logs: $state. Press Control-C to stop the devices."
wait
