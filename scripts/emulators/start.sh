#!/usr/bin/env bash
# Starts an emulated Matter device of each type Lumen supports, and a light behind a
# bridge, runs a command while they run, and stops them when it ends.
#
# Usage: scripts/emulators/start.sh <all-devices-app> <state directory> [--reset] -- <command...>
#
# The command gets the devices' setup codes and the certificates that make a debug build
# of Lumen trust them, in environment variables:
#
# - LUMEN_EMULATOR_<NAME>: the setup code of each device, such as LUMEN_EMULATOR_DIMMABLE_LIGHT.
# - LUMEN_DEVELOPMENT_PAA_ROOTS and LUMEN_DEVELOPMENT_CD_SIGNERS: property list arrays of
#   base64 DER certificates, for the -LumenDevelopmentPAARoots and
#   -LumenDevelopmentCDSigners launch arguments.
#
# Each device keeps its fabric and state in <state directory>, so a device added to Lumen
# stays added across runs; --reset forgets them all.
set -euo pipefail

usage="usage: start.sh <all-devices-app> <state directory> [--reset] -- <command...>"
app="${1:?$usage}"
state="${2:?$usage}"
shift 2
if [[ "${1:-}" == "--reset" ]]; then
    rm -rf "$state"
    shift
fi
[[ "${1:-}" == "--" && $# -gt 1 ]] || { echo "$usage" >&2; exit 2; }
shift
sdk="$(cd "$(dirname "$app")/../.." && pwd)"

# Name, UDP port, setup discriminator, and the all-devices-app endpoints; the passcode is
# the SDK's test default. A manual setup code carries only a discriminator's top four
# bits, so they differ there.
devices=(
    "on-off-plug-in-unit 5541 3840 on-off-plug-in-unit:1"
    "dimmable-plug-in-unit 5542 3584 dimmable-plug-in-unit:1"
    "mounted-on-off-control 5543 3328 mounted-on-off-control:1"
    "mounted-dimmable-load-control 5544 3072 mounted-dimmable-load-control:1"
    "on-off-light 5545 2816 on-off-light:1"
    "dimmable-light 5546 2560 dimmable-light:1"
    "color-temperature-light 5547 2304 color-temperature-light:1"
    "extended-color-light 5548 2048 extended-color-light:1"
    "bridged-dimmable-light 5549 1792 aggregator:1 bridged-node:2,parent=1 dimmable-light:3,parent=2"
)

mkdir -p "$state"
pids=()
stop() {
    [[ ${#pids[@]} -gt 0 ]] && kill "${pids[@]}" 2>/dev/null || true
}
trap stop EXIT

for device in "${devices[@]}"; do
    read -r name port discriminator endpoints <<<"$device"
    arguments=()
    for endpoint in $endpoints; do
        arguments+=(--device "$endpoint")
    done
    # Advertise on the loopback interface only, which is lo0, always interface 1: the
    # devices are reachable from this Mac alone, and the firewall, which doesn't filter
    # loopback, never stands between them and Lumen.
    "$app" "${arguments[@]}" --port "$port" --discriminator "$discriminator" \
        --interface-id 1 --KVS "$state/$name.kvs" >"$state/$name.log" 2>&1 &
    pids+=("$!")
done

# The devices log their manual pairing codes once they are ready to be commissioned.
printf '\n%-30s %s\n' "Device" "Setup code"
for device in "${devices[@]}"; do
    read -r name _ <<<"$device"
    code=""
    for _ in {1..50}; do
        code="$(sed -n 's/.*Manual pairing code: \[\([0-9]*\)\].*/\1/p' "$state/$name.log" | head -1)"
        [[ -n "$code" ]] && break
        sleep 0.2
    done
    [[ -n "$code" ]] || { echo "$name didn't start; see $state/$name.log" >&2; exit 1; }
    printf '%-30s %s\n' "$name" "$code"
    variable="LUMEN_EMULATOR_$(tr 'a-z-' 'A-Z_' <<<"$name")"
    export "$variable=$code"
done
echo

# Base64 DER in a property list array: base64 has characters that only a quoted string
# may hold. A PEM body is the DER in base64.
der() { printf '"%s"' "$(base64 -i "$1" | tr -d '\n')"; }
pem() { printf '"%s"' "$(sed '/-----/d' "$1" | tr -d '\n')"; }
certificates="$sdk/credentials"
LUMEN_DEVELOPMENT_PAA_ROOTS="($(der "$certificates/development/paa-root-certs/Chip-Test-PAA-FFF1-Cert.der"),$(der "$certificates/development/paa-root-certs/Chip-Test-PAA-NoVID-Cert.der"))"
LUMEN_DEVELOPMENT_CD_SIGNERS="($(pem "$certificates/test/certification-declaration/Chip-Test-CD-Signing-Cert.pem"))"
export LUMEN_DEVELOPMENT_PAA_ROOTS LUMEN_DEVELOPMENT_CD_SIGNERS

"$@"
