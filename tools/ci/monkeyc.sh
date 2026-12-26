#!/usr/bin/env bash
# Builds one app and runs its unit tests in a headless simulator. CI runs this inside the
# ghcr.io/matco/connectiq-tester image (SDK, device files, simulator and Xvfb), once per app:
#   docker run --rm -v "$PWD:/app" -v "$KEY:/key.der:ro" -w /app --entrypoint bash <image> tools/ci/monkeyc.sh field
# The glance app, the widget and the API build compile generated copies of the rules: run
# "python3 tools/gen_shared.py" first, and for weekly-widget tools/gen_weekly_light.py after it. The widget defaults to the vivoactive 4 (ROADMAP #052).
# SCREENS=1 (glance only) then captures its screens and compares them with the approved ones
# (tools/screens/, ROADMAP #041). With SCREENS_RESULT=<file> (CI), the outcome goes to that file
# and a screens change doesn't fail the script: the Screens job reports it (ROADMAP #045).
# The signing key is a throwaway made by the workflow; the real one never leaves the dev PC.
set -uo pipefail

APP=${1:-field}
DEFAULT_DEVICE=vivoactive5
[[ $APP == widget || $APP == weekly-widget ]] && DEFAULT_DEVICE=vivoactive4
# A watch of each other kind in apps/weekly-widget/monkey.jungle, which compiles other files: built, not run.
KINDS=
[[ $APP == weekly-widget ]] && KINDS="fr945 fenix5plus"
DEVICE=${DEVICE:-$DEFAULT_DEVICE}
KEY=${KEY:-/key.der}
# The same PRG names as Sim.cmd (AGENTS.md explains why they never change).
case $APP in
    field) PRG=PointTally.prg ;;
    glance) PRG=Tally.prg ;;
    widget) PRG=TallyWidget.prg ;;
    api) PRG=TallyApi.prg ;;
    weekly) PRG=Weekly.prg ;;
    weekly-widget) PRG=WeeklyWidget.prg ;;
    *) echo "::error::Unknown app '$APP' (field, glance, widget, api, weekly or weekly-widget)"; exit 1 ;;
esac
DIR=apps/$APP
LOGS=$(mktemp -d)
SCREENS=${SCREENS:-0}
[[ $APP == glance ]] || SCREENS=0
# Xvfb keeps its framebuffer in this file, which the screenshots read.
export SCREENS_FBDIR=${SCREENS_FBDIR:-/tmp/fb}
mkdir -p "$SCREENS_FBDIR"

# The simulator starts while the apps build: it's ready long before they are.
export DISPLAY=:1
Xvfb "$DISPLAY" -screen 0 1280x1024x24 -fbdir "$SCREENS_FBDIR" >/dev/null 2>&1 &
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
builds="release test"
if (( SCREENS )); then
    # The screens build: the app's manifest with the tour as its entry (tools/screens/screens.jungle).
    mkdir -p tools/screens/gen
    sed 's/entry="TallyApp"/entry="ScreensApp"/' "$DIR/manifest.xml" >tools/screens/gen/manifest.xml
    monkeyc -f tools/screens/screens.jungle -d "$DEVICE" -y "$KEY" -l 3 -o "$DIR/bin/screens/$PRG" >"$LOGS/screens" 2>&1 &
    screens=$!
    builds="$builds screens"
fi
wait $release; release_status=$?
wait $test; test_status=$?
screens_status=0
(( SCREENS )) && { wait $screens; screens_status=$?; }
for build in $builds; do
    echo "::group::${build^} build: $APP ($DEVICE)"
    cat "$LOGS/$build"
    echo "::endgroup::"
done
(( release_status == 0 )) || { echo "::error title=Release build failed ($APP)::see the release build log"; exit 1; }
(( test_status == 0 )) || { echo "::error title=Test build failed ($APP)::see the test build log"; exit 1; }
for kind in $KINDS; do
    monkeyc -f "$DIR/monkey.jungle" -d "$kind" -y "$KEY" -l 3 -o "$DIR/bin/$kind/$PRG" \
        || { echo "::error title=Release build failed ($APP, $kind)::see above"; exit 1; }
done
(( screens_status == 0 )) || { echo "::error title=Screens build failed ($APP)::see the screens build log"; exit 1; }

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
if [[ $last != PASSED* ]]; then
    echo "::error title=Unit tests failed ($APP)::${last:-no output from the simulator}"
    exit 1
fi
(( SCREENS )) || exit 0

# The screenshots: one line per problem, then a summary line (tools/screens/compare.py).
echo "::group::Screens: capture"
python3 tools/screens/capture.py "$DIR/bin/screens/$PRG" --device "$DEVICE" | tee "$LOGS/capture"
capture_status=${PIPESTATUS[0]}
echo "::endgroup::"
python3 tools/screens/compare.py | tee "$LOGS/compare"
compare_status=${PIPESTATUS[0]}
grep '^NEAR BUDGET,' "$LOGS/compare" | while IFS= read -r line; do
    echo "::warning title=Memory near its budget ($APP)::$line"
done
screens_ok=1
(( capture_status != 0 || compare_status != 0 )) && screens_ok=0
# In CI the screens are their own check (ROADMAP #045): the result goes to $SCREENS_RESULT for
# the Screens job, and this job stays green when only the screens differ. Run by hand, without
# SCREENS_RESULT, a change still fails here.
if [[ -n ${SCREENS_RESULT:-} ]]; then
    { (( screens_ok )) && echo pass || echo fail; grep -h '' "$LOGS/capture" "$LOGS/compare"; } >"$SCREENS_RESULT"
    exit 0
fi
if (( ! screens_ok )); then
    summary=$(tail -1 "$LOGS/compare")
    echo "::error title=Screens changed or failed ($APP)::${summary:-the capture failed}; the new images are in the screens artifact"
    exit 1
fi
