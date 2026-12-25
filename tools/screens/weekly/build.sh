#!/usr/bin/env bash
# Captures the simple app's screens (apps/weekly) for its store page, with made-up figures. Runs
# inside the simulator image, as tools/ci/monkeyc.sh does; run "python3 tools/gen_shared.py" first.
# Writes store-<screen>.png, the bare round screens, into $1.
set -euo pipefail
cd "$(dirname "$0")/../../.."
OUT=${1:-tools/screens/bin/weekly}
KEY=${KEY:-/key.der}
DEVICE=${DEVICE:-vivoactive5}
HERE=tools/screens/weekly
export SCREENS_FBDIR=/tmp/fb DISPLAY=:1
mkdir -p "$SCREENS_FBDIR" "$HERE/gen"
rm -rf "$HERE/gen/source"
cp -r apps/weekly/source "$HERE/gen/source"
sed -i 's/Time\.now()/Shot.now()/g; s/Time\.today()/Shot.today()/g' "$HERE"/gen/source/*.mc
sed 's/entry="WeeklyApp"/entry="ShotApp"/' apps/weekly/manifest.xml >"$HERE/gen/manifest.xml"
monkeyc -f "$HERE/weekly.jungle" -d "$DEVICE" -y "$KEY" -l 1 -o "$HERE/bin/Weekly.prg"
Xvfb "$DISPLAY" -screen 0 1280x1024x24 -fbdir "$SCREENS_FBDIR" >/dev/null 2>&1 &
trap 'kill $(jobs -p) 2>/dev/null; pkill -x simulator' EXIT
for _ in $(seq 50); do [ -e /tmp/.X11-unix/X1 ] && break; sleep 0.1; done
python3 tools/screens/capture.py "$HERE/bin/Weekly.prg" --device "$DEVICE" --out "$OUT" --manifest apps/weekly/manifest.xml
