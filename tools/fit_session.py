"""Print the session summary and timer events from Garmin FIT activity files.

Used to verify PointTally's SESSION log lines against what the watch itself recorded:
compare start (unix), elapsed seconds, avg HR, sport and distance.

    py tools/fit_session.py <activity.fit> [<activity.fit> ...]

Minimal stdlib-only FIT reader: it decodes just the session (18) and event (21) messages.
"""
import struct
import sys
from datetime import datetime

FIT_EPOCH = 631065600  # 1989-12-31T00:00:00Z as unix time
SESSION, EVENT, RECORD = 18, 21, 20
SESSION_FIELDS = {2: "start_time", 5: "sport", 7: "total_elapsed_time", 8: "total_timer_time",
                  9: "total_distance", 16: "avg_heart_rate", 17: "max_heart_rate", 253: "timestamp"}
EVENT_FIELDS = {0: "event", 1: "event_type", 253: "timestamp"}
# Per-second samples, used by spike_reconstruct.py to compare the watch's own average with a
# mean of the samples themselves (ROADMAP #027). 255 means no reading.
RECORD_FIELDS = {3: "heart_rate", 253: "timestamp"}
TIMER_EVENT_TYPES = {0: "start", 1: "stop", 4: "stop_all", 8: "stop_disable_all"}
INVALID_U32 = 0xFFFFFFFF
INVALID_U8 = 0xFF
FIELDS_BY_MESSAGE = {SESSION: SESSION_FIELDS, EVENT: EVENT_FIELDS, RECORD: RECORD_FIELDS}


def read_uint(raw, little):
    if len(raw) not in (1, 2, 4):
        return None
    fmt = {1: "B", 2: "H", 4: "I"}[len(raw)]
    return struct.unpack(("<" if little else ">") + fmt, raw)[0]


def parse(path, messages=(SESSION, EVENT)):
    """Yield (global message number, {field name: value}) for the message types asked for.

    The default is session and event messages. Pass messages=(SESSION, RECORD) to also decode
    the per-second records, which are thousands per file and only some callers want."""
    with open(path, "rb") as f:
        data = f.read()
    header_size = data[0]
    data_size = struct.unpack("<I", data[4:8])[0]
    pos, end = header_size, header_size + data_size
    definitions = {}
    while pos < end:
        record_header = data[pos]
        pos += 1
        if record_header & 0x80:  # compressed timestamp header: always a data message
            local, is_definition = (record_header >> 5) & 0x3, False
        else:
            local, is_definition = record_header & 0x0F, bool(record_header & 0x40)

        if is_definition:
            has_dev_fields = bool(record_header & 0x20)
            little = data[pos + 1] == 0
            global_num = read_uint(data[pos + 2:pos + 4], little)
            num_fields = data[pos + 4]
            pos += 5
            fields = []
            for _ in range(num_fields):
                fields.append((data[pos], data[pos + 1]))
                pos += 3
            dev_size = 0
            if has_dev_fields:
                num_dev = data[pos]
                pos += 1
                for _ in range(num_dev):
                    dev_size += data[pos + 1]
                    pos += 3
            definitions[local] = (global_num, little, fields, dev_size)
            continue

        global_num, little, fields, dev_size = definitions[local]
        raw = {}
        for num, size in fields:
            raw[num] = data[pos:pos + size]
            pos += size
        pos += dev_size
        if global_num in messages:
            names = FIELDS_BY_MESSAGE.get(global_num, {})
            yield global_num, {name: read_uint(raw[n], little) for n, name in names.items() if n in raw}


def local_time(fit_seconds):
    return datetime.fromtimestamp(fit_seconds + FIT_EPOCH).strftime("%Y-%m-%d %H:%M:%S")


def report(path):
    print(f"=== {path} ===")
    for global_num, rec in parse(path):
        if global_num == EVENT and rec.get("event") == 0:  # event 0 = timer
            kind = TIMER_EVENT_TYPES.get(rec.get("event_type"), rec.get("event_type"))
            print(f"timer {kind:<16} at {local_time(rec['timestamp'])}")
        elif global_num == SESSION:
            print("SESSION:")
            print(f"  start            {local_time(rec['start_time'])}  (unix {rec['start_time'] + FIT_EPOCH})")
            print(f"  sport            {rec.get('sport')}")
            print(f"  elapsed          {rec['total_elapsed_time'] / 1000:.1f} s")
            print(f"  timer            {rec['total_timer_time'] / 1000:.1f} s")
            print(f"  avg / max HR     {rec.get('avg_heart_rate')} / {rec.get('max_heart_rate')}")
            distance = rec.get("total_distance")
            if distance not in (None, INVALID_U32):
                print(f"  distance         {distance / 100:.0f} m")
                timer = rec["total_timer_time"] / 1000
                if timer > 0:  # Garmin's average speed, over timer time as the speed tiers use
                    print(f"  avg speed        {distance / 100 / timer * 3.6:.2f} km/h")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for fit_path in sys.argv[1:]:
        report(fit_path)
