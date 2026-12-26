#!/usr/bin/env bash
# Checks Weekly Points on many watches (#022): tools/watches/check.py says what. ci.yml's
# "Many watches (weekly)" job runs this inside the same image as monkeyc.sh, and only when asked.
# The signing key is a throwaway made by the workflow; the real one never leaves the dev PC.
set -uo pipefail

# As monkeyc.sh's headless display, but larger: some watches' pictures don't fit that one.
# check.py starts and restarts the simulator itself.
export DISPLAY=:1
export SCREENS_FBDIR=${SCREENS_FBDIR:-/tmp/fb}
mkdir -p "$SCREENS_FBDIR"
Xvfb "$DISPLAY" -screen 0 1600x1600x24 -fbdir "$SCREENS_FBDIR" >/dev/null 2>&1 &
trap 'kill $(jobs -p) 2>/dev/null' EXIT
for _ in $(seq 50); do [ -e /tmp/.X11-unix/X1 ] && break; sleep 0.1; done

# The older watches' copies (weekly-widget).
grep -rlE "Time\.(now|today)\(\)" apps/weekly/source apps/weekly-widget tools/watches tools/watches-older --include=*.mc | grep -v front/Shot.mc | xargs sed -i -E "s/\bTime\.(now|today)\(\)/Shot.\1()/g"
[[ ${1:-} == older:* ]] && python3 tools/gen_weekly_light.py
python3 tools/watches/check.py "$@"
