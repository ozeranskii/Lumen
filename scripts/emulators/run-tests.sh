#!/usr/bin/env bash
# Runs a command, such as xcodebuild test, with the variables start.sh sets passed on to
# the test runner: xcodebuild hands a test runner each TEST_RUNNER_-prefixed variable
# without its prefix.
#
# Usage: scripts/emulators/start.sh ... -- scripts/emulators/run-tests.sh <command...>
set -euo pipefail

for variable in $(compgen -e | grep '^LUMEN_'); do
    export "TEST_RUNNER_$variable=${!variable}"
done
exec "$@"
