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
    glance) PRG=Tally.prg ;;
    *) echo "::error::Unknown app '$APP' (field or glance)"; exit 1 ;;
esac
DIR=apps/$APP
LOGS=$(mktemp -d)

# The simulator starts while the apps build: it's ready long before they are.
export DISPLAY=:1
Xvfb "$DISPLAY" -screen 0 1280x1024x24 >/dev/null 2>&1 &
# The simulator crashes if it starts before the display exists (seen while building #041).
for _ in $(seq 50); do [ -e /tmp/.X11-unix/X1 ] && break; sleep 0.1; done
simulator >/dev/null 2>&1 &
trap 'kill $(jobs -p) 2>/dev/null' EXIT

# The release and test builds run side by side (about 3 s faster per app on a 4-core runner),
# each into its own log, printed in order afterwards. Same flags as Sim.cmd: strict type
# checking (-l 3).
monkeyc -f "$DIR/monkey.jungle" -d "$DEVICE" -y "$KEY" -l 3 -o "$DIR/bin/$PRG" >"$LOGS/release" 2>&1 &
release=$!
monkeyc -f "$DIR/monkey.jungle" -d "$DEVICE" -y "$KEY" -l 3 --unit-test -o "$DIR/bin/test/$PRG" >"$LOGS/test" 2>&1 &
test=$!
wait $release; release_status=$?
wait $test; test_status=$?
for build in release test; do
    echo "::group::${build^} build: $APP ($DEVICE)"
    cat "$LOGS/$build"
    echo "::endgroup::"
done
(( release_status == 0 )) || { echo "::error title=Release build failed ($APP)::see the release build log"; exit 1; }
(( test_status == 0 )) || { echo "::error title=Test build failed ($APP)::see the test build log"; exit 1; }

# Wait for the simulator to listen on its port, not a fixed time (it was an 8 s sleep before
# #041). Capped, so a simulator that never starts fails here instead of inside monkeydo.
started=$SECONDS
until (exec 3<>/dev/tcp/127.0.0.1/1234) 2>/dev/null; do
    if (( SECONDS - started >= 30 )); then
        echo "::error title=Simulator didn't start ($APP)::nothing on port 1234 after 30 s"
        exit 1
    fi
    sleep 0.2
done

# simrun.py starts the tests as monkeydo -t does, in under a second instead of 11 (it explains
# why), and prints the same output: the last line is PASSED or FAILED, with the counts.
python3 tools/ci/simrun.py "$DIR/bin/test/$PRG" "$DEVICE" --manifest "$DIR/manifest.xml" --test --timeout 120 \
    | tee "$LOGS/results"
last=$(grep -v '^[[:space:]]*$' "$LOGS/results" | tail -1)
if [[ $last == PASSED* ]]; then
    exit 0
fi
echo "::error title=Unit tests failed ($APP)::${last:-no output from the simulator}"
exit 1
