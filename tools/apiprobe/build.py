"""Builds the Personal API probe (tools/apiprobe) for the VA5 as apps/glance/bin/Tally.prg, so
Deploy-Watch.cmd -Project glance -NoBuild copies it to the watch. A plain Deploy-Watch.cmd
-Project glance afterwards puts the real app back. Never shipped (api-heart-rate, 8 Dec)."""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
GLANCE = os.path.join(ROOT, "apps", "glance")


def sdk_bin():
    cfg = os.path.join(os.environ["APPDATA"], "Garmin", "ConnectIQ", "current-sdk.cfg")
    with open(cfg, encoding="utf-8") as f:
        return os.path.join(f.read().strip(), "bin")


def main():
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_shared.py")], check=True)
    with open(os.path.join(GLANCE, "manifest.xml"), encoding="utf-8") as f:
        manifest = f.read()
    manifest, n = re.subn(r'entry="TallyApp"', 'entry="ProbeApp"', manifest)
    assert n == 1, "the manifest's entry wasn't TallyApp"
    os.makedirs(os.path.join(HERE, "gen"), exist_ok=True)
    with open(os.path.join(HERE, "gen", "manifest.xml"), "w", encoding="utf-8") as f:
        f.write(manifest)
    out = os.path.join(GLANCE, "bin", "Tally.prg")
    key = os.path.join(os.path.expanduser("~"), ".garmin", "developer_key.der")
    cmd = ["java", "-Xms32m", "-Xmx384m", "-XX:+UseSerialGC", "-Dfile.encoding=UTF-8",
           "-cp", os.path.join(sdk_bin(), "monkeybrains.jar"), "com.garmin.monkeybrains.Monkeybrains",
           "-f", os.path.join(HERE, "apiprobe.jungle"), "-d", "vivoactive5", "-y", key, "-l", "3", "-o", out]
    return subprocess.run(cmd).returncode


if __name__ == "__main__":
    sys.exit(main())
