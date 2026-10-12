"""Run a Connect IQ app, or its unit tests, in a running simulator, faster than monkeydo.

    python3 tools/ci/simrun.py <app.prg> <device> [--test] [--until <text>] [--timeout <s>]

monkeydo pushes the PRG and its debug XML to the simulator over its shell transport, which
manages about 23 KB/s and holds each push of 100 KB or more for 5.5 s: 11 s per launch for the
glance app (measured 12 Oct, ROADMAP #041). This copies both files straight into the
simulator's file system instead (/tmp/com.garmin.connectiq/GARMIN, where those pushes land)
and sends the same three commands monkeydo sends afterwards, so the app starts in under a
second.

The app's output is printed as monkeydo prints it, one line per println. It stops when the app
ends (tests end by themselves), when a line contains the --until text, or after --timeout
seconds (exit code 3). This leans on the simulator's undocumented shell protocol, which is
pinned with the CI image: when the image changes and this breaks, monkeydo still works.

Stdlib only, like the other CI scripts. It runs inside the simulator image.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import xml.etree.ElementTree as ET

SHELL = os.environ.get("CIQ_SHELL", "/connectiq/bin/shell")
SIM_ROOT = os.environ.get("CIQ_SIM_ROOT", "/tmp/com.garmin.connectiq/GARMIN")
TRANSPORT = ["--transport=tcp", "--transport_args=127.0.0.1:1234"]
# "[3][E6B2...][0]text\n": an app's println, with its newlines escaped.
OUTPUT_RE = re.compile(r"^\[\d+\]\[[0-9A-Fa-f]{32}\]\[\d+\](?P<text>.*)$")
TERMINATED_RE = re.compile(r"\[\d+\]\[\d+\]appTerminated [0-9A-Fa-f]{32}\s*$")


def app_id(manifest_path):
    root = ET.parse(manifest_path).getroot()
    for element in root.iter():
        if element.tag.endswith("application"):
            return element.get("id")
    raise ValueError(f"no application id in {manifest_path}")


def install(prg):
    """Copies the PRG and its debug XML where monkeydo's pushes would put them."""
    name = os.path.basename(prg).upper()
    media = os.path.join(SIM_ROOT, "APPS", "MEDIA")
    debug = os.path.join(SIM_ROOT, "Debug")
    os.makedirs(media, exist_ok=True)
    os.makedirs(debug, exist_ok=True)
    shutil.copyfile(prg, os.path.join(media, name))
    if os.path.exists(prg + ".debug.xml"):
        shutil.copyfile(prg + ".debug.xml", os.path.join(debug, name + ".DEBUG.XML"))


def decode(line):
    """The app's text in one shell line, or None for the shell's own lines."""
    match = OUTPUT_RE.match(line.rstrip("\r\n"))
    if match is None:
        return None
    text = match.group("text").replace("\\n", "\n")
    return text[:-1] if text.endswith("\n") else text


def run(prg, device, app, test, until, timeout):
    install(prg)
    command = "runAllTests" if test else "startApp"
    shell = subprocess.Popen(
        [SHELL, *TRANSPORT], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
    )
    shell.stdin.write(f"ciq\n[1][0]openDevice {device}\n[2][0]{command} {app}\n")
    shell.stdin.flush()
    timer = threading.Timer(timeout, shell.kill)
    timer.start()
    status = 3
    try:
        for line in shell.stdout:
            text = decode(line)
            if text is not None:
                print(text, flush=True)
                if until and until in text:
                    status = 0
                    break
            elif TERMINATED_RE.search(line):
                status = 0
                break
    finally:
        timer.cancel()
        if shell.poll() is None:
            shell.kill()
        shell.wait()
    if status != 0:
        print(f"simrun: no end after {timeout} s", file=sys.stderr)
    return status


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("prg")
    parser.add_argument("device")
    parser.add_argument("--manifest", required=True, help="the app's manifest.xml, for its id")
    parser.add_argument("--test", action="store_true", help="run the unit tests")
    parser.add_argument("--until", help="stop at the first line containing this")
    parser.add_argument("--timeout", type=float, default=120)
    args = parser.parse_args(argv)
    started = time.monotonic()
    status = run(args.prg, args.device, app_id(args.manifest), args.test, args.until, args.timeout)
    print(f"simrun: {time.monotonic() - started:.1f} s", file=sys.stderr)
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
