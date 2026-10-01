#!/usr/bin/env bash
# Builds PointTally and runs its unit tests in a headless simulator. CI runs this inside the
# ghcr.io/matco/connectiq-tester image (SDK, device files, simulator and Xvfb):
#   docker run --rm -v "$PWD:/app" -v "$KEY:/key.der:ro" -w /app --entrypoint bash <image> tools/ci/monkeyc.sh
# The signing key is a throwaway made by the workflow; the real one never leaves the dev PC.
set -uo pipefail

DEVICE=${DEVICE:-vivoactive5}
KEY=${KEY:-/key.der}

echo "::group::Release build ($DEVICE)"
# Same flags as Sim.cmd build: strict type checking (-l 3).
monkeyc -f apps/field/monkey.jungle -d "$DEVICE" -y "$KEY" -l 3 -o apps/field/bin/PointTally.prg || exit 1
echo "::endgroup::"

echo "::group::Test build"
# Keep the file name PointTally.prg (CLAUDE.md explains why).
monkeyc -f apps/field/monkey.jungle -d "$DEVICE" -y "$KEY" -l 3 --unit-test -o apps/field/bin/test/PointTally.prg || exit 1
echo "::endgroup::"

echo "::group::Start the simulator"
export DISPLAY=:1
Xvfb "$DISPLAY" -screen 0 1280x1024x24 >/dev/null 2>&1 &
simulator >/dev/null 2>&1 &
trap 'kill $(jobs -p) 2>/dev/null' EXIT
sleep 8
echo "::endgroup::"

# monkeydo exits non-zero even when every test passes, so read its output instead: the last
# line is PASSED or FAILED, with the counts.
monkeydo apps/field/bin/test/PointTally.prg "$DEVICE" -t | tee /tmp/results.txt
last=$(grep -v '^[[:space:]]*$' /tmp/results.txt | tail -1)
if [[ $last == PASSED* ]]; then
    exit 0
fi
echo "::error title=Unit tests failed::${last:-no output from the simulator}"
exit 1
