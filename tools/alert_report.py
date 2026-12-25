"""How Weekly Points' alerts do (weekly-alerts): each step alert, and each workout's estimate beside
Garmin's own figure for it, from the watch's logs.

    py tools/alert_report.py                 # reads watch_data/logs, as Check-Watch.cmd does
    py tools/alert_report.py --log FILE ...  # other logs

The app keeps its last 40 ALERT lines (Data.mc says what each holds) and prints them as it opens, so
open it before pulling the log. Every line seen goes into a ledger, watch_data/alerts/alerts.csv, which
outlives the watch's log. Nothing here leaves the PC. Stdlib only.
"""
import argparse
import csv
import os
import re
import sys
from datetime import datetime

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(REPO_ROOT, "watch_data")
LINE_RE = re.compile(r"^(\d{9,}),ALERT,([a-z]+),(.+)$")
SYNC_RE = re.compile(r"^\d{9,},SYNC,wake,ok,(?:-?\d+,){3}(\d+)$")
OUTCOMES = {"sent", "off", "open", "fail"}
SPORTS = {1: "run", 2: "ride", 5: "swim", 10: "training", 11: "walk", 7: "soccer", 15: "row", 17: "hike"}


def log_files(paths):
    """Every .TXT and .BAK in the folders, and files given by name."""
    for path in paths:
        if os.path.isdir(path):
            for name in sorted(os.listdir(path)):
                if name.upper().endswith((".TXT", ".BAK")):
                    yield os.path.join(path, name)
        elif os.path.exists(path):
            yield path


def read_logs(paths):
    """(the ALERT lines as (epoch, kind, rest), the free bytes of the wakes that asked Garmin)."""
    lines, free = set(), []
    for path in log_files(paths):
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                match = LINE_RE.match(line.strip())
                if match:
                    lines.add((int(match[1]), match[2], match[3]))
                match = SYNC_RE.match(line.strip())
                if match:
                    free.append(int(match[1]))
    return lines, free


def read_ledger(path):
    if not os.path.exists(path):
        return set()
    with open(path, encoding="utf-8", newline="") as f:
        return {(int(r["epoch"]), r["kind"], r["rest"]) for r in csv.DictReader(f)}


def write_ledger(path, lines):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="") as f:
        out = csv.writer(f)
        out.writerow(["epoch", "kind", "rest"])
        out.writerows(sorted(lines))


def numbers(rest):
    """The comma-separated whole numbers of `rest`, or None when it holds anything else."""
    try:
        return [int(n) for n in rest.split(",")]
    except ValueError:
        return None


def workouts(lines):
    """Per workout start: what the watch estimated, and Garmin's answer once there is one."""
    found = {}
    for epoch, kind, rest in sorted(lines):
        values = numbers(rest)
        if kind == "workout" and values and len(values) == 8:
            start, seconds, metres, sport, samples, total, bpm, points = values
            found.setdefault(start, {}).update(
                start=start, minutes=seconds // 60, sport=sport, metres=metres, samples=samples,
                read=total / samples if samples else None, bpm=bpm, points=points, at=epoch)
        elif kind == "garmin" and values and len(values) == 6 and values[0] in found:
            # The first answer is the one that replaced the estimate.
            found[values[0]].setdefault("garmin", {"at": epoch, "bpm": values[1], "minutes": values[2] // 60,
                                                   "points": values[3]})
        elif kind == "gone" and values and values[0] in found:
            found[values[0]]["gone"] = True
    return [found[k] for k in sorted(found)]


def when(epoch):
    return f"{datetime.fromtimestamp(epoch):%Y-%m-%d %H:%M}"


def report(lines, free):
    out = ["Weekly Points alerts", ""]
    if not lines:
        return out + ["No ALERT lines yet. Open Weekly Points on the watch, then pull again."]

    rows = workouts(lines)
    out += ["Workouts: the watch's estimate beside Garmin's figure",
            f"{'when':<17}{'sport':<10}{'min':>4}{'watch bpm':>11}{'Garmin bpm':>12}{'estimate':>10}{'Garmin':>8}{'wait':>10}"]
    for w in rows:
        answer = w.get("garmin")
        out.append(f"{when(w['start']):<17}{SPORTS.get(w['sport'], w['sport']):<10}{w['minutes']:>4}"
                   f"{(format(w['read'], '.1f') if w['read'] else '-'):>11}{(answer['bpm'] if answer else '-'):>12}"
                   f"{w['points']:>10}{(answer['points'] if answer else 'gone' if w.get('gone') else '-'):>8}"
                   f"{(str((answer['at'] - w['at']) // 60) + ' min' if answer else '-'):>10}"
                   + ("  DIFFERENT" if answer and answer["points"] != w["points"] else ""))
    if not rows:
        out.append("none yet")
    answered = [w for w in rows if "garmin" in w]
    if answered:
        right = sum(w["garmin"]["points"] == w["points"] for w in answered)
        out.append(f"Estimates that matched Garmin's points: {right} of {len(answered)}")
        gaps = [w["garmin"]["bpm"] - w["read"] for w in answered if w["read"] and w["garmin"]["bpm"] > 0]
        if gaps:
            out.append(f"Garmin's heart rate above the watch's samples: {sum(gaps) / len(gaps):.1f} bpm on average, "
                       f"{min(gaps):.1f} to {max(gaps):.1f} (the app adds {added_bpm()})")
    missed = [rest for _, kind, rest in lines if kind == "workout" and rest.startswith("none")]
    if missed:
        out.append(f"Finished workouts the watch's history didn't have: {len(missed)}")

    out += ["", "Step tiers"]
    tiers = [(epoch, numbers(rest)) for epoch, kind, rest in sorted(lines) if kind == "steps"]
    out += [f"{when(epoch):<17}{v[0]:>7,} steps, the {v[1]}-point tier" for epoch, v in tiers if v and len(v) == 2] or ["none yet"]

    out += ["", "Alerts"]
    told = [(epoch, kind, rest.split(",")) for epoch, kind, rest in sorted(lines) if kind in OUTCOMES]
    words = {"sent": "shown", "off": "not shown, alerts are off", "open": "not shown, the app was open",
             "fail": "FAILED"}
    out += [f"{when(epoch):<17}{parts[0]:<8}{words[kind]}" for epoch, kind, parts in told] or ["none yet"]

    spare = [int(parts[2]) for _, _, parts in told if len(parts) == 3 and parts[2].isdigit()]
    out += ["", "Background memory left, of 64 KB"]
    # A line written while the app was open has the app's memory, far more than 64 KB.
    spare = [n for n in spare if n < 65536]
    out.append(f"least at an alert: {min(spare) / 1024:.1f} KB" if spare else "at an alert: none yet")
    out.append(f"least after asking Garmin: {min(free) / 1024:.1f} KB" if free else "after asking Garmin: none in this log")
    return out


def added_bpm():
    """Estimate.ADD_BPM, read from the app so this can't go stale."""
    with open(os.path.join(REPO_ROOT, "apps", "weekly", "source", "Estimate.mc"), encoding="utf-8") as f:
        return int(re.search(r"const ADD_BPM = (\d+);", f.read())[1])


def main(argv=None):
    ap = argparse.ArgumentParser(description="Weekly Points' alerts and estimates against Garmin's figures")
    ap.add_argument("--data", default=DATA, help="the pulled data folder (default: watch_data)")
    ap.add_argument("--log", nargs="+", help="logs or folders of them (default: <data>/logs)")
    args = ap.parse_args(argv)
    lines, free = read_logs(args.log or [os.path.join(args.data, "logs")])
    ledger = os.path.join(args.data, "alerts", "alerts.csv")
    lines |= read_ledger(ledger)
    if lines:
        write_ledger(ledger, lines)
    text = "\n".join(report(lines, free))
    print(text)
    if os.path.isdir(args.data):
        with open(os.path.join(args.data, "alert_report.txt"), "w", encoding="utf-8") as f:
            f.write(text + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
