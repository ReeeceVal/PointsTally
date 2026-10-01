#!/usr/bin/env bash
# Builds one app and runs its unit tests in a headless simulator. CI runs this inside the
# ghcr.io/matco/connectiq-tester image (SDK, device files, simulator and Xvfb), once per app:
#   docker run --rm -v "$PWD:/app" -v "$KEY:/key.der:ro" -w /app --entrypoint bash <image> tools/ci/monkeyc.sh field
# The glance app compiles generated copies of the rules: run "python3 tools/gen_shared.py" first.
# The signing key is a throwaway made by the workflow; the real one never leaves the dev PC.
set -uo pipefail

APP=${1:-field}
DEVICE=${DEVICE:-vivoactive5}
KEY=${KEY:-/key.der}
# The same PRG names as Sim.cmd (CLAUDE.md explains why they never change).
case $APP in
    field) PRG=PointTally.prg ;;
    glance) PRG=ReconSpike.prg ;;
    *) echo "::error::Unknown app '$APP' (field or glance)"; exit 1 ;;
esac
DIR=apps/$APP

echo "::group::Release build: $APP ($DEVICE)"
# Same flags as Sim.cmd build: strict type checking (-l 3).
monkeyc -f "$DIR/monkey.jungle" -d "$DEVICE" -y "$KEY" -l 3 -o "$DIR/bin/$PRG" || exit 1
echo "::endgroup::"

echo "::group::Test build: $APP"
monkeyc -f "$DIR/monkey.jungle" -d "$DEVICE" -y "$KEY" -l 3 --unit-test -o "$DIR/bin/test/$PRG" || exit 1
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
monkeydo "$DIR/bin/test/$PRG" "$DEVICE" -t | tee /tmp/results.txt
last=$(grep -v '^[[:space:]]*$' /tmp/results.txt | tail -1)
if [[ $last == PASSED* ]]; then
    exit 0
fi
echo "::error title=Unit tests failed ($APP)::${last:-no output from the simulator}"
exit 1
