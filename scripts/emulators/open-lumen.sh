#!/usr/bin/env bash
# Opens a debug build of Lumen that trusts the emulated devices start.sh runs, and waits
# for Control-C, which stops the devices.
#
# Usage: scripts/emulators/start.sh ... -- scripts/emulators/open-lumen.sh <Lumen.app>
set -euo pipefail

lumen="${1:?usage: open-lumen.sh <Lumen.app>}"
open -n -a "$lumen" --args \
    -LumenDevelopmentPAARoots "$LUMEN_DEVELOPMENT_PAA_ROOTS" \
    -LumenDevelopmentCDSigners "$LUMEN_DEVELOPMENT_CD_SIGNERS"
echo "Add each device in Lumen with File > Add Light from Another App and its setup code."
echo "Press Control-C to stop the devices."
while true; do
    sleep 3600
done
