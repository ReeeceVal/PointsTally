#!/usr/bin/env bash
# Runs the screens tour on each other screen type of the launch list (store-screens):
# tools/ci/screen_sets.py says what. CI's Screens tour job runs this inside the same image as
# monkeyc.sh. The signing key is a throwaway made by the workflow; the real one never leaves the dev PC.
set -uo pipefail

# The same headless display as monkeyc.sh. capture.py starts and restarts the simulator itself.
export DISPLAY=:1
export SCREENS_FBDIR=${SCREENS_FBDIR:-/tmp/fb}
mkdir -p "$SCREENS_FBDIR"
Xvfb "$DISPLAY" -screen 0 1280x1024x24 -fbdir "$SCREENS_FBDIR" >/dev/null 2>&1 &
trap 'kill $(jobs -p) 2>/dev/null' EXIT
for _ in $(seq 50); do [ -e /tmp/.X11-unix/X1 ] && break; sleep 0.1; done

# The screens build: the app's manifest with the tour as its entry.
mkdir -p tools/screens/gen
sed 's/entry="TallyApp"/entry="ScreensApp"/' apps/glance/manifest.xml >tools/screens/gen/manifest.xml

python3 tools/ci/screen_sets.py
