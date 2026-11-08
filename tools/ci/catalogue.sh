#!/usr/bin/env bash
# Captures the screen catalogue on every watch the glance app supports (screen-catalogue). CI's
# catalogue.yml runs this inside the same image as monkeyc.sh, and only when asked: it's on no
# push or PR. Each watch ends up in tools/screens/bin/catalogue/<device>/. A watch that can't be
# built or captured gets a FAILED.txt there, and the page reports it; the rest carry on.
# "catalogue.sh --rebuild <device> <summaries file>" is what capture.py calls between its runs.
# The signing key is a throwaway made by the workflow; the real one never leaves the dev PC.
set -uo pipefail

KEY=${KEY:-/key.der}
MANIFEST=apps/glance/manifest.xml

build() { # <device> [summaries file]
    python3 tools/screens/catalogue/gen.py ${2:+--summaries "$2"} || return 1
    monkeyc -f tools/screens/catalogue.jungle -d "$1" -y "$KEY" -l 3 -o "apps/glance/bin/catalogue/$1/Tally.prg"
}

if [[ ${1:-} == --rebuild ]]; then
    build "$2" "$3"
    exit
fi

# The same headless display as monkeyc.sh. capture.py starts and restarts the simulator itself.
export DISPLAY=:1
export SCREENS_FBDIR=${SCREENS_FBDIR:-/tmp/fb}
mkdir -p "$SCREENS_FBDIR"
Xvfb "$DISPLAY" -screen 0 1280x1024x24 -fbdir "$SCREENS_FBDIR" >/dev/null 2>&1 &
trap 'kill $(jobs -p) 2>/dev/null' EXIT
for _ in $(seq 50); do [ -e /tmp/.X11-unix/X1 ] && break; sleep 0.1; done

mkdir -p tools/screens/gen
sed 's/entry="TallyApp"/entry="ScreensApp"/' "$MANIFEST" >tools/screens/gen/manifest.xml

captured=0
for device in $(sed -n 's/.*<iq:product id="\([^"]*\)".*/\1/p' "$MANIFEST"); do
    out=tools/screens/bin/catalogue/$device
    rm -rf "$out"
    mkdir -p "$out" "apps/glance/bin/catalogue/$device"
    echo "::group::Catalogue: $device"
    if ! build "$device" >"$out/build.log" 2>&1; then
        cat "$out/build.log"
        echo "the catalogue build failed" >"$out/FAILED.txt"
    elif ! python3 tools/screens/capture.py "apps/glance/bin/catalogue/$device/Tally.prg" --device "$device" --out "$out" \
            --catalogue --rebuild "bash tools/ci/catalogue.sh --rebuild $device $out/summaries.txt"; then
        echo "the capture reported problems (see the CI log)" >"$out/FAILED.txt"
        captured=$((captured + 1))
    else
        captured=$((captured + 1))
    fi
    echo "::endgroup::"
    [[ -f $out/FAILED.txt ]] && echo "::warning title=Catalogue ($device)::$(cat "$out/FAILED.txt")"
done
(( captured > 0 )) || { echo "::error title=Catalogue::no watch could be captured"; exit 1; }
