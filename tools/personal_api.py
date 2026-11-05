"""Garmin's Personal API, on the PC (ROADMAP personal-api): exact heart rates for the quality report.

Garmin's free, read-only Personal API returns each activity's summary, including its average
heart rate. This script asks it about your workouts, so the quality report can set the API's
average beside the FIT file's, and measures what a watch-side fetch would need (how soon a new
workout appears, how big the responses are). Nothing here touches the watch.

    py tools/personal_api.py token            exchange the key for a token; print its lifetime
    py tools/personal_api.py fetch            store the summaries of the pulled workouts
    py tools/personal_api.py probe            measure response sizes and how far back the list goes
    py tools/personal_api.py watch            after saving a workout: minutes until it appears

The key is yours alone: make it in Garmin Connect on the web (Personal API key), then save it,
by itself on one line, in ~/.garmin/personal_api_key (no extension), or set the environment
variable GARMIN_PERSONAL_API_KEY. This script never prints, logs or stores the key or the token;
the token is cached under watch_data/personal_api/ (gitignored) and reused while more than an
hour of it is left.

Garmin's own client (github.com/garmin/connect-personal-api-python, Apache 2.0) is the reference
for the paths and the token exchange. The response's field names are undocumented, so they are
read in one place (api_summary) and a missing one fails loudly.
"""
import argparse
import base64
import csv
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_sessions import DEFAULT_DATA  # noqa: E402

BASE_URL = "https://personal.connectapi.garmin.com"
TOKEN_PATH = "/personalapitoken-service/personal-api/personal-api-key/token"
SEARCH_PATH = "/activitylist-service/activities/search/activities"
ACTIVITY_PATH = "/activity-service/activity/{id}"
KEY_ENV = "GARMIN_PERSONAL_API_KEY"
KEY_FILE = os.path.join(os.path.expanduser("~"), ".garmin", "personal_api_key")
# A token is reused while more than this is left of it (as Garmin's client does).
REFRESH_WINDOW_S = 3600
TIMEOUT_S = 30
PAGE = 100
USER_AGENT = "PointTally-tools"
# The summary's field names, which Garmin doesn't document. Read only here.
HR_FIELD = "averageHR"
ID_FIELD = "activityId"
START_MS_FIELD = "beginTimestamp"     # epoch milliseconds, UTC
START_GMT_FIELD = "startTimeGMT"      # "2026-11-01 07:12:33", UTC
DURATION_FIELD = "duration"           # seconds

EXIT_NO_KEY = 2

HOWTO = f"""No Personal API key found.
  1. Sign in to Garmin Connect on the web and open the Personal API key page
     (developer.garmin.com/gc-developer-program/personal/personal-api links to it).
  2. Create a key, accept the terms, pick how long it lasts. Garmin shows it only once.
  3. Save it, by itself on one line, in {KEY_FILE}
     (a plain text file with no extension), or set {KEY_ENV}."""


class ApiError(Exception):
    """A failed call, with nothing secret in its message."""


# ---------------------------------------------------------------- the key and the token

def find_key(env=None, path=KEY_FILE):
    """The key from the environment or the key file, or None. Whitespace and a BOM (Notepad's)
    around it are dropped."""
    env = os.environ if env is None else env
    if env.get(KEY_ENV, "").strip():
        return env[KEY_ENV].strip()
    try:
        with open(path, encoding="utf-8-sig") as f:
            key = f.read().strip()
    except FileNotFoundError:
        return None
    return key or None


def misnamed_key_file(path=KEY_FILE):
    """The key saved under another name, as Notepad does by adding .txt; None if not."""
    for suffix in (".txt", ".txt.txt"):
        if os.path.exists(path + suffix):
            return path + suffix
    return None


def describe_key(key):
    """Its length and which kinds of character it holds; never the key itself."""
    kinds = [name for name, pattern in (("lower case", "[a-z]"), ("upper case", "[A-Z]"),
                                        ("digits", "[0-9]"))
             if re.search(pattern, key)]
    others = sorted(set(re.sub("[A-Za-z0-9]", "", key)))
    if others:
        kinds.append("also " + " ".join(others))
    return f"{len(key)} characters ({', '.join(kinds)})"


def jwt_claims(token):
    """The token's claims, unverified (the server checks it). Raises ApiError if it isn't a JWT."""
    try:
        payload = token.split(".")[1]
        return json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
    except (IndexError, ValueError) as exc:
        raise ApiError("the token endpoint didn't return a JWT") from exc


def fingerprint(key):
    return hashlib.sha256(f"{BASE_URL}\0{key}".encode()).hexdigest()


def cached_token(cache_path, key, now):
    """The cached token if it was made from this key and has more than an hour left."""
    try:
        with open(cache_path, encoding="utf-8") as f:
            cache = json.load(f)
        if cache["fingerprint"] == fingerprint(key) and cache["expires_at"] - now > REFRESH_WINDOW_S:
            return cache["access_token"], float(cache["expires_at"])
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return None


def save_token(cache_path, key, token, expires_at):
    os.makedirs(os.path.dirname(cache_path), exist_ok=True)
    with open(cache_path, "w", encoding="utf-8") as f:
        json.dump({"fingerprint": fingerprint(key), "access_token": token, "expires_at": expires_at}, f)


def get_token(key, cache_path, http, now=None):
    """(token, expires_at, fresh): the cached token, or a new one from the key."""
    now = time.time() if now is None else now
    cached = cached_token(cache_path, key, now)
    if cached:
        return cached[0], cached[1], False
    status, body = http("POST", TOKEN_PATH, None, {"Authorization": f"ApiKey {key}", "Accept": "*/*"})
    if status in (401, 403):
        raise ApiError(f"the key was refused ({status}): check it was copied whole, and hasn't "
                       "expired or been deleted in Garmin Connect")
    if status != 200:
        raise ApiError(f"POST {TOKEN_PATH} returned {status}: {snippet(body)}")
    token = body.decode("utf-8").strip()
    expires_at = float(jwt_claims(token)["exp"])
    save_token(cache_path, key, token, expires_at)
    return token, expires_at, True


# ---------------------------------------------------------------- HTTP

def snippet(body, limit=200):
    text = body.decode("utf-8", errors="replace") if isinstance(body, bytes) else str(body)
    return re.sub(r"\s+", " ", text)[:limit]


def urllib_http(method, path, params, headers):
    """(status, body bytes). Never raises on an HTTP status; raises ApiError on no connection."""
    url = BASE_URL + path + ("?" + urllib.parse.urlencode(params) if params else "")
    request = urllib.request.Request(url, method=method, data=b"" if method == "POST" else None,
                                     headers={"User-Agent": USER_AGENT, **headers})
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT_S) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()
    except (urllib.error.URLError, TimeoutError) as exc:
        raise ApiError(f"couldn't reach {BASE_URL}: {getattr(exc, 'reason', exc)}") from exc


class Client:
    """GETs with the bearer token, as raw bytes (so sizes can be measured) and as JSON."""

    def __init__(self, key, cache_path, http=urllib_http):
        self.key, self.cache_path, self.http = key, cache_path, http
        self.calls = 0

    def get_raw(self, path, params=None):
        token, _, _ = get_token(self.key, self.cache_path, self.http)
        self.calls += 1
        status, body = self.http("GET", path, params, {"Authorization": f"Bearer {token}",
                                                       "Accept": "application/json"})
        if status == 429:
            raise ApiError(f"rate limited on GET {path} after {self.calls} call(s) this run")
        if status != 200:
            raise ApiError(f"GET {path} returned {status}: {snippet(body)}")
        return body

    def get(self, path, params=None):
        body = self.get_raw(path, params)
        return json.loads(body) if body.strip() else None

    def search(self, start_date=None, end_date=None, start=0, limit=PAGE):
        params = {"start": start, "limit": limit}
        if start_date:
            params["startDate"] = start_date.isoformat()
        if end_date:
            params["endDate"] = end_date.isoformat()
        result = self.get(SEARCH_PATH, params)
        if not isinstance(result, list):
            raise ApiError(f"the activity search didn't return a list: {snippet(json.dumps(result))}")
        return result

    def all_between(self, start_date, end_date):
        out, start = [], 0
        while True:
            page = self.search(start_date, end_date, start, PAGE)
            out += page
            if len(page) < PAGE:
                return out
            start += PAGE


# ---------------------------------------------------------------- reading a summary

def api_summary(activity):
    """(id, start epoch, average HR or None, duration s or None) from one activity summary.
    The field names are Garmin's, undocumented; a summary with no start fails loudly."""
    if START_MS_FIELD in activity and activity[START_MS_FIELD] is not None:
        start = int(activity[START_MS_FIELD]) // 1000
    elif activity.get(START_GMT_FIELD):
        start = int(datetime.strptime(activity[START_GMT_FIELD], "%Y-%m-%d %H:%M:%S")
                    .replace(tzinfo=timezone.utc).timestamp())
    else:
        raise ApiError(f"an activity summary has no {START_MS_FIELD} or {START_GMT_FIELD}; "
                       f"its fields are {', '.join(sorted(activity))[:300]}")
    hr = activity.get(HR_FIELD)
    duration = activity.get(DURATION_FIELD)
    return (activity.get(ID_FIELD), start, None if hr in (None, 0) else float(hr),
            None if duration is None else float(duration))


def check_hr_field(activities):
    """Fails loudly when no summary has the HR field: Garmin renamed it."""
    if activities and not any(HR_FIELD in a for a in activities):
        near = sorted({k for a in activities for k in a if "hr" in k.lower() or "heart" in k.lower()})
        raise ApiError(f"no activity has {HR_FIELD}; heart-rate-like fields: {', '.join(near) or 'none'}")


def load_api_activities(folder):
    """[(start epoch, average HR)] from the summaries fetch stored; [] when there are none."""
    out = []
    if not os.path.isdir(folder):
        return out
    for name in sorted(os.listdir(folder)):
        if name.endswith(".json"):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                _, start, hr, _ = api_summary(json.load(f))
            out.append((start, hr))
    return out


# ---------------------------------------------------------------- commands

def api_dir(data):
    return os.path.join(data, "personal_api")


def fit_date_range(data, fallback_days=28, today=None):
    """The local dates the pulled FIT files cover, or the last fallback_days when there are none."""
    from check_sessions import fit_files, read_fit
    starts = []
    for path in fit_files([os.path.join(data, "fit")]):
        activity, _ = read_fit(path)
        if activity:
            starts.append(activity.start)
    today = today or date.today()
    if not starts:
        return today - timedelta(days=fallback_days), today
    return (datetime.fromtimestamp(min(starts)).date() - timedelta(days=1),
            datetime.fromtimestamp(max(starts)).date() + timedelta(days=1))


def cmd_token(client, key):
    token, expires_at, fresh = get_token(key, client.cache_path, client.http)
    claims = jwt_claims(token)
    left = expires_at - time.time()
    print(f"Key: {describe_key(key)}")
    print(f"Token: {'new' if fresh else 'cached'}, {len(token)} characters, "
          f"expires {datetime.fromtimestamp(expires_at):%a %d %b %Y %H:%M} ({left / 3600:.1f} h left)")
    if "iat" in claims:
        print(f"  lifetime when issued: {(claims['exp'] - claims['iat']) / 3600:.1f} h")
    scopes = next((claims[k] for k in ("scope", "scopes", "scp", "authorities") if k in claims), None)
    print(f"  scopes: {scopes if scopes is not None else 'none in the token'}")
    print(f"  claims present: {', '.join(sorted(claims))}")
    return 0


def cmd_fetch(client, data, days=None):
    if days:
        start_date, end_date = date.today() - timedelta(days=days), date.today()
    else:
        start_date, end_date = fit_date_range(data)
    activities = client.all_between(start_date, end_date)
    check_hr_field(activities)
    folder = os.path.join(api_dir(data), "activities")
    os.makedirs(folder, exist_ok=True)
    with_hr = 0
    for activity in activities:
        activity_id, start, hr, _ = api_summary(activity)
        with_hr += hr is not None
        with open(os.path.join(folder, f"{activity_id or start}.json"), "w", encoding="utf-8") as f:
            json.dump(activity, f, indent=1)
    print(f"Personal API: {len(activities)} activities from {start_date} to {end_date}, "
          f"{with_hr} with an average heart rate, stored in {folder}")
    return 0


def oldest_index(client, pause=0.5):
    """The index of the oldest activity the list returns, found by doubling then halving
    (about 2 log2(n) calls). -1 when the list is empty."""
    def exists(i):
        time.sleep(pause)
        return bool(client.search(start=i, limit=1))
    if not exists(0):
        return -1
    low, high = 0, 1
    while exists(high):
        low, high = high, high * 2
    while high - low > 1:
        mid = (low + high) // 2
        low, high = (mid, high) if exists(mid) else (low, mid)
    return low


def cmd_probe(client, data):
    lines = [f"Personal API probe, {datetime.now():%Y-%m-%d %H:%M}"]
    one = client.get_raw(SEARCH_PATH, {"start": 0, "limit": 1})
    newest = json.loads(one)
    if not newest:
        print("No activities in the list.")
        return 1
    activity_id, start, hr, _ = api_summary(newest[0])
    lines.append(f"  smallest query: GET {SEARCH_PATH}?start=0&limit=1: {len(one)} bytes, "
                 f"{len(newest[0])} fields, {HR_FIELD} {'present' if HR_FIELD in newest[0] else 'MISSING'}")
    detail = client.get_raw(ACTIVITY_PATH.format(id=activity_id))
    lines.append(f"  details: GET {ACTIVITY_PATH}: {len(detail)} bytes")
    for param in ("fields", "select", "include"):
        trimmed = client.get_raw(SEARCH_PATH, {"start": 0, "limit": 1, param: f"{HR_FIELD},{START_MS_FIELD}"})
        lines.append(f"  trimming with {param}=: {len(trimmed)} bytes"
                     + (" (no effect)" if len(trimmed) == len(one) else " (CHANGED the size)"))
    index = oldest_index(client)
    oldest = client.search(start=index, limit=1)[0]
    _, oldest_start, _, _ = api_summary(oldest)
    lines.append(f"  history: {index + 1} activities, the oldest from "
                 f"{datetime.fromtimestamp(oldest_start):%Y-%m-%d}")
    lines.append(f"  calls this run: {client.calls}, none rate limited")
    text = "\n".join(lines)
    print(text)
    os.makedirs(api_dir(data), exist_ok=True)
    with open(os.path.join(api_dir(data), "probe.txt"), "a", encoding="utf-8") as f:
        f.write(text + "\n\n")
    return 0


ARRIVAL_FIELDS = ["watched_from", "appeared", "activity_start", "activity_end", "minutes_after_end",
                  "minutes_watching", "polls"]


def arrival_row(watched_from, appeared, summary, polls):
    _, start, _, duration = summary
    end = start + (duration or 0)
    return {"watched_from": f"{datetime.fromtimestamp(watched_from):%Y-%m-%d %H:%M:%S}",
            "appeared": f"{datetime.fromtimestamp(appeared):%Y-%m-%d %H:%M:%S}",
            "activity_start": f"{datetime.fromtimestamp(start):%Y-%m-%d %H:%M:%S}",
            "activity_end": f"{datetime.fromtimestamp(end):%Y-%m-%d %H:%M:%S}",
            "minutes_after_end": f"{(appeared - end) / 60:.1f}",
            "minutes_watching": f"{(appeared - watched_from) / 60:.1f}",
            "polls": polls}


def append_arrival(path, row):
    new = not os.path.exists(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "a", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=ARRIVAL_FIELDS)
        if new:
            writer.writeheader()
        writer.writerow(row)


def cmd_watch(client, data, every=60, max_minutes=120, clock=time.time, sleep=time.sleep):
    watched_from = clock()
    first = client.search(start=0, limit=1)
    before = api_summary(first[0])[0] if first else None
    if first:
        print(f"Newest activity now: {datetime.fromtimestamp(api_summary(first[0])[1]):%a %d %b %H:%M}. "
              "If that's the one you just saved, it has already arrived.")
    print(f"Checking every {every} s for up to {max_minutes} min. Ctrl+C stops.")
    polls = 0
    while clock() - watched_from < max_minutes * 60:
        sleep(every)
        polls += 1
        newest = client.search(start=0, limit=1)
        if newest and api_summary(newest[0])[0] != before:
            row = arrival_row(watched_from, clock(), api_summary(newest[0]), polls)
            append_arrival(os.path.join(api_dir(data), "arrival.csv"), row)
            print(f"Appeared {row['minutes_after_end']} min after the activity ended "
                  f"({row['minutes_watching']} min after watching began); saved to arrival.csv")
            return 0
    print(f"Nothing new after {max_minutes} min.")
    return 1


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("command", choices=["token", "fetch", "probe", "watch"])
    ap.add_argument("--data", default=DEFAULT_DATA, help="the pulled watch data (default: watch_data)")
    ap.add_argument("--days", type=int, help="fetch: the last N days instead of the FIT files' dates")
    ap.add_argument("--if-key", action="store_true", help="exit quietly when there's no key (Check-Watch)")
    ap.add_argument("--every", type=int, default=60, help="watch: seconds between checks")
    ap.add_argument("--max-minutes", type=int, default=120, help="watch: give up after this long")
    args = ap.parse_args(argv)

    key = find_key()
    if key is None:
        if args.if_key:
            return 0
        misnamed = misnamed_key_file()
        print(HOWTO)
        if misnamed:
            print(f"\nFound {misnamed}: rename it to drop the {misnamed[len(KEY_FILE):]}.")
        return EXIT_NO_KEY
    client = Client(key, os.path.join(api_dir(args.data), "token.json"))
    try:
        if args.command == "token":
            return cmd_token(client, key)
        if args.command == "fetch":
            return cmd_fetch(client, args.data, args.days)
        if args.command == "probe":
            return cmd_probe(client, args.data)
        return cmd_watch(client, args.data, args.every, args.max_minutes)
    except ApiError as exc:
        print(f"Personal API: {exc}")
        return 1
    except KeyboardInterrupt:
        print("\nStopped.")
        return 1


if __name__ == "__main__":
    sys.exit(main())
