#!/usr/bin/env python3
"""Compare altitude and speed of several recordings of the same ski day.

Reads Skitracker backups (.json), Skitracker raw data (.skireplay) and Sensor Logger exports (.zip or folder with
Location.csv / Barometer.csv) and checks them against known station altitudes. Standard library only.

    python3 -I scripts/compare_tracks.py --date 2026-12-27 --stations stations.csv \\
        iPhone=backup-iphone.json "Android=backup-android.json" "iPhone SL=sensorlogger.zip"

stations.csv (local time, `;` or `,`):   time;name;altitude
                                         10:12;Idalp;2320
All altitudes in the report are metres above sea level.
"""
import argparse
import base64
import bisect
import csv
import io
import json
import math
import statistics as st
import struct
import sys
import zipfile
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

APPLE_EPOCH = 978307200
GEOID_ISCHGL = 49.6      # EGM96, Idalp; Sensor Logger's "altitude" is above the ellipsoid
MAX_V_ACC = 8.0          # VerticalTuning.maxVerticalAccuracy
MAX_SPEED_ACC = 2.0      # TrackingTuning.maxSpeedAccuracy
STATION_WINDOW = 45      # s around the noted time


class Track:
    """One recording. Every series is a sorted list of (epoch seconds, value)."""

    def __init__(self, name):
        self.name = name
        self.shown = []      # altitude as shown by the app
        self.gps = []        # raw GPS altitude
        self.baro = []       # relative barometer altitude
        self.pressure = []   # hPa
        self.speed = []      # m/s
        self.v_acc = []
        self.speed_acc = []
        self.notes = []

    def finish(self):
        for key in ("shown", "gps", "baro", "pressure", "speed", "v_acc", "speed_acc"):
            getattr(self, key).sort()
        return self

    @property
    def altitude(self):
        return self.shown or self.gps

    def clip(self, t0, t1):
        for key in ("shown", "gps", "baro", "pressure", "speed", "v_acc", "speed_acc"):
            setattr(self, key, [p for p in getattr(self, key) if t0 <= p[0] < t1])


# Readers

def iso(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()


def decode_points(data):
    """TrackPointCodec v1-v5, see docs/formats.md. Yields (t, alt, speed, gpsAlt, vAcc)."""
    version = data[0]
    size = {1: 36, 2: 52, 3: 64, 4: 45, 5: 73}.get(version)
    if size is None or (len(data) - 1) % size:
        raise ValueError(f"unknown track point format {version}")
    for i in range(1, len(data), size):
        t, _, _, alt, speed, _ = struct.unpack_from("<dddfff", data, i)
        gps = v_acc = None
        if version >= 4:
            gps, v_acc = (None if math.isnan(x) else x for x in struct.unpack_from("<ff", data, i + size - 9))
        yield t + APPLE_EPOCH, alt, speed, gps, v_acc


def read_backup(name, text):
    track = Track(name)
    for day in json.loads(text)["days"]:
        for t, alt, speed, gps, v_acc in decode_points(base64.b64decode(day["points"])):
            track.shown.append((t, alt))
            track.speed.append((t, speed))
            if gps is not None:
                track.gps.append((t, gps))
            if v_acc is not None:
                track.v_acc.append((t, v_acc))
    return track.finish()


def read_replay(name, text):
    lines = [json.loads(x) for x in text.splitlines() if x.strip()]
    start = iso(lines[0]["startDate"])
    track = Track(name)
    for r in lines[1:]:
        t = start + r.get("t", 0)
        if r["type"] == "location":
            for key, out in (("alt", track.gps), ("vAcc", track.v_acc), ("speed", track.speed), ("speedAcc", track.speed_acc)):
                if key in r:
                    out.append((t, r[key]))
        elif r["type"] == "altitude":
            track.baro.append((t, r["rel"]))
            if "pressure" in r:
                track.pressure.append((t, r["pressure"] * 10))
    return track.finish()


def read_sensor_logger(name, files, geoid):
    track = Track(name)

    def rows(filename):
        for path, text in files.items():
            if path.rsplit("/", 1)[-1].lower() == filename:
                for row in csv.DictReader(io.StringIO(text)):
                    yield float(row["time"]) / 1e9, row

    def num(row, key):
        try:
            v = float(row.get(key) or "nan")
        except ValueError:
            return None
        return v if math.isfinite(v) else None

    converted = False
    for t, row in rows("location.csv"):
        v_acc = num(row, "verticalAccuracy")
        msl = num(row, "altitudeAboveMeanSeaLevel")
        if msl is None and num(row, "altitude") is not None:
            msl, converted = num(row, "altitude") - geoid, True
        if msl is not None and (v_acc is None or v_acc >= 0):
            track.gps.append((t, msl))
        for key, out in (("verticalAccuracy", track.v_acc), ("speed", track.speed), ("speedAccuracy", track.speed_acc)):
            v = num(row, key)
            if v is not None and v >= 0:
                out.append((t, v))
    for t, row in rows("barometer.csv"):
        for key, out in (("relativeAltitude", track.baro), ("pressure", track.pressure)):
            v = num(row, key)
            if v is not None:
                out.append((t, v))
    if converted:
        track.notes.append(f"no sea-level altitude in the export, subtracted {geoid:.1f} m geoid height")
    return track.finish()


def load(name, path, geoid):
    path = Path(path)
    if path.is_dir():
        files = {str(p): p.read_text(encoding="utf-8-sig") for p in path.rglob("*.csv")}
        return read_sensor_logger(name, files, geoid)
    if path.suffix.lower() == ".zip":
        with zipfile.ZipFile(path) as z:
            wanted = [n for n in z.namelist() if n.rsplit("/", 1)[-1].lower() in ("location.csv", "barometer.csv")]
            return read_sensor_logger(name, {n: z.read(n).decode("utf-8-sig") for n in wanted}, geoid)
    text = path.read_text(encoding="utf-8-sig")
    return read_replay(name, text) if path.suffix.lower() == ".skireplay" else read_backup(name, text)


def read_stations(path, day, zone):
    text = Path(path).read_text(encoding="utf-8-sig")
    delimiter = ";" if ";" in text.splitlines()[0] else ","
    out = []
    for row in csv.DictReader(io.StringIO(text), delimiter=delimiter):
        clock = [int(x) for x in row["time"].strip().split(":")]
        t = datetime(day.year, day.month, day.day, *clock, tzinfo=zone).timestamp()
        out.append((t, row["name"].strip(), float(row["altitude"].replace(",", "."))))
    return sorted(out)


# Maths

def around(series, t, half=STATION_WINDOW):
    a = bisect.bisect_left(series, (t - half,))
    b = bisect.bisect_right(series, (t + half, math.inf))
    return st.median(v for _, v in series[a:b]) if b > a else None


def value_at(series, t, max_gap=10):
    i = bisect.bisect_left(series, (t,))
    if i < len(series) and series[i][0] == t:
        return series[i][1]
    if i == 0 or i == len(series) or series[i][0] - series[i - 1][0] > max_gap:
        return None
    (ta, a), (tb, b) = series[i - 1], series[i]
    return a + (b - a) * (t - ta) / (tb - ta)


def elevation(series, hysteresis):
    """ElevationCounter of the apps."""
    up = down = 0.0
    anchor = None
    for _, h in series:
        if anchor is None:
            anchor = h
        elif abs(h - anchor) >= hysteresis:
            up += max(h - anchor, 0)
            down += max(anchor - h, 0)
            anchor = h
    return up, down


def smoothed(series, n=15):
    """Centred median like VerticalReanalysis; raw GPS noise would count as thousands of metres."""
    v = [x for _, x in series]
    half = n // 2
    return [(t, st.median(v[max(0, i - half):i + half + 1])) for i, (t, _) in enumerate(series)]


def fit(xs, ys):
    mx, my = st.fmean(xs), st.fmean(ys)
    sxx = sum((x - mx) ** 2 for x in xs)
    slope = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sxx
    return slope, my - slope * mx


def sustained_max(speed, n=3):
    """Highest speed held for n samples (SpeedEstimator)."""
    v = [x for _, x in speed]
    return max((min(v[i:i + n]) for i in range(len(v) - n + 1)), default=0.0)


def restarts(baro):
    """The barometer jumps by more than anyone can climb: its zero was reset."""
    return [b[0] for a, b in zip(baro, baro[1:]) if abs(b[1] - a[1]) > 30 + 15 * (b[0] - a[0])]


# Report

def report(tracks, stations, zone, out=print):
    def clock(t):
        return datetime.fromtimestamp(t, zone).strftime("%H:%M:%S")

    out("== Recordings ==")
    for tr in tracks:
        if not tr.altitude:
            out(f"{tr.name}: no altitude data")
            continue
        series = tr.shown or smoothed(tr.gps)
        up, down = elevation(series, 2 if tr.shown else 4)
        out(f"{tr.name}: {clock(tr.altitude[0][0])}-{clock(tr.altitude[-1][0])}, up {up:.0f} m, down {down:.0f} m, "
            f"highest {max(v for _, v in series):.0f} m, lowest {min(v for _, v in series):.0f} m")
        for note in tr.notes:
            out(f"  note: {note}")
        if tr.v_acc:
            bad = sum(v > MAX_V_ACC or v <= 0 for _, v in tr.v_acc) / len(tr.v_acc)
            out(f"  vertical accuracy: median {st.median(v for _, v in tr.v_acc):.1f} m, "
                f"{bad:.0%} of fixes too inaccurate for Skitracker (> {MAX_V_ACC:.0f} m)")
        if tr.speed_acc:
            bad = sum(v > MAX_SPEED_ACC for _, v in tr.speed_acc) / len(tr.speed_acc)
            out(f"  speed accuracy: {bad:.0%} of fixes too inaccurate (> {MAX_SPEED_ACC:.0f} m/s), Skitracker then uses positions")
        for t in restarts(tr.baro):
            out(f"  WARNING barometer restarted from zero at {clock(t)}")

    if stations:
        out("\n== Altitude at the stations (measured minus true, m) ==")
        for tr in tracks:
            for label, series in (("shown", tr.shown), ("GPS", tr.gps)):
                rows = [(t, n, h, around(series, t)) for t, n, h in stations]
                rows = [r for r in rows if r[3] is not None]
                if not rows:
                    continue
                errors = [m - h for _, _, h, m in rows]
                out(f"{tr.name}, {label}: mean {st.fmean(errors):+.1f}, spread {st.pstdev(errors):.1f}")
                for (t, n, h, m), e in zip(rows, errors):
                    out(f"  {clock(t)} {n}: {m:.0f} instead of {h:.0f} ({e:+.0f})")
                if len(rows) >= 3 and abs(st.fmean(errors)) > 30 and st.pstdev(errors) < 10:
                    out("  -> constant offset: looks like ellipsoid height instead of sea level")
            rows = [(h, around(tr.baro, t)) for t, _, h in stations]
            rows = [r for r in rows if r[1] is not None]
            if len(rows) >= 2 and max(h for h, _ in rows) - min(h for h, _ in rows) >= 100 and not restarts(tr.baro):
                scale, _ = fit([h for h, _ in rows], [b for _, b in rows])
                out(f"{tr.name}, barometer: scale {scale:.3f} (1.000 = exact, above 1 = too many metres, typical in the cold)")

    out("\n== Pairs (first minus second) ==")
    for i, a in enumerate(tracks):
        for b in tracks[i + 1:]:
            if not a.altitude or not b.altitude:
                continue
            t0 = math.ceil(max(a.altitude[0][0], b.altitude[0][0]))
            t1 = int(min(a.altitude[-1][0], b.altitude[-1][0]))
            alt = [(t, x - y) for t in range(t0, t1 + 1)
                   if (x := value_at(a.altitude, t)) is not None and (y := value_at(b.altitude, t)) is not None]
            if len(alt) < 60:
                out(f"{a.name} / {b.name}: hardly any common time")
                continue
            d = [v for _, v in alt]
            slope = fit([t / 3600 for t, _ in alt], d)[0] if alt[-1][0] - alt[0][0] >= 3600 else None
            out(f"{a.name} / {b.name}: altitude median {st.median(d):+.1f} m, spread {st.pstdev(d):.1f} m"
                + (f", drift {slope:+.1f} m/h" if slope is not None else ""))
            speed = [x - y for t in range(t0, t1 + 1)
                     if (x := value_at(a.speed, t)) is not None and (y := value_at(b.speed, t)) is not None and max(x, y) > 1]
            if speed:
                out(f"  speed while moving: median {st.median(speed) * 3.6:+.1f} km/h, spread {st.pstdev(speed) * 3.6:.1f} km/h")

    out("\n== Top speed ==")
    for tr in tracks:
        if tr.speed:
            t, v = max(tr.speed, key=lambda p: p[1])
            out(f"{tr.name}: held for 3 samples {sustained_max(tr.speed) * 3.6:.1f} km/h, single peak {v * 3.6:.1f} km/h at {clock(t)}")


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("tracks", nargs="+", metavar="NAME=FILE")
    p.add_argument("--date", required=True, type=datetime.fromisoformat, help="ski day, YYYY-MM-DD")
    p.add_argument("--stations", help="CSV with time;name;altitude")
    p.add_argument("--geoid", type=float, default=GEOID_ISCHGL, help="geoid height in m (default: Ischgl)")
    p.add_argument("--zone", type=ZoneInfo, default=ZoneInfo("Europe/Vienna"))
    a = p.parse_args(argv)
    midnight = datetime(a.date.year, a.date.month, a.date.day, tzinfo=a.zone)
    tracks = []
    for item in a.tracks:
        name, sep, path = item.partition("=")
        if not sep:
            p.error(f"expected NAME=FILE, got {item}")
        track = load(name, path, a.geoid)
        track.clip(midnight.timestamp(), (midnight + timedelta(days=1)).timestamp())
        tracks.append(track)
    report(tracks, read_stations(a.stations, a.date, a.zone) if a.stations else [], a.zone)


if __name__ == "__main__":
    sys.exit(main())
