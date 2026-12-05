#!/usr/bin/env python3
"""Erzeugt einen synthetischen Skitag als .skireplay (JSON Lines).

Phase 0: Die Geometrie ist eine grobe Näherung an Ischgl (Tal → Idalp → Gipfelbereich),
noch nicht die echten OSM-Pisten. Ab Phase 3 ersetzt `fetch_resort.py` die Linien durch echte
Pisten und Lifte.

Format (siehe Skitracker/Infrastructure/Replay/ReplayRecord.swift):
  Zeile 1: {"type":"header", "version":1, "name":..., "startDate":ISO8601, "source":"synthetic"}
  danach:  {"t": Sekunden seit Start, "type": "location"|"altitude"|"activity"|"truth", ...}
  "truth" markiert die echte Segmentart (run/lift/pause/queue/walk) für Golden-Tests;
  die App ignoriert diese Zeilen beim Abspielen.

Aufruf:
  python3 Tools/make_replay.py [--seed 7] [--out Skitracker/Resources/Replays/ischgl_synthetic_day.skireplay]
"""
import argparse
import json
import math
import random
from datetime import datetime, timezone

EARTH_R = 6_371_000.0

# Grobe Stützpunkte (lat, lon, Höhe in m). Nur Näherungen für Phase 0.
VALLEY = (47.0118, 10.2925, 1400.0)      # Talstation Ischgl
IDALP = (46.9849, 10.3104, 2310.0)       # Idalp
TOP = (46.9725, 10.2990, 2720.0)         # oberer Bereich (Palinkopf-Gegend)
TOP_B = (46.9700, 10.3260, 2650.0)       # zweiter Gipfelpunkt (Höllspitz-Gegend)


def offset(p, north_m, east_m):
    lat, lon, alt = p
    dlat = north_m / EARTH_R
    dlon = east_m / (EARTH_R * math.cos(math.radians(lat)))
    return (lat + math.degrees(dlat), lon + math.degrees(dlon), alt)


def local_vec(a, b):
    """Nord/Ost-Abstand in Metern von a nach b."""
    north = math.radians(b[0] - a[0]) * EARTH_R
    east = math.radians(b[1] - a[1]) * EARTH_R * math.cos(math.radians(a[0]))
    return north, east


def bearing_deg(a, b):
    n, e = local_vec(a, b)
    return (math.degrees(math.atan2(e, n)) + 360.0) % 360.0


class Day:
    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.t = 0.0
        self.lines = []
        self.pos = VALLEY
        self.base_alt = VALLEY[2]
        self.last_alt_t = -10.0
        self.outliers_left = 3
        # Sollwerte aus der rauschfreien Bewegung (für Golden-Tests)
        self.true_distance = 0.0
        self.true_ascent = 0.0
        self.true_descent = 0.0
        self.true_max_speed = 0.0
        self.true_moving_time = 0.0
        self._true_prev = None

    # --- Ausgabe -----------------------------------------------------------
    def emit(self, obj):
        self.lines.append(json.dumps(obj, separators=(",", ":")))

    def truth(self, kind):
        self.emit({"t": round(self.t, 2), "type": "truth", "kind": kind})

    def activity(self, kind, confidence="high"):
        self.emit({"t": round(self.t, 2), "type": "activity", "activity": kind, "confidence": confidence})

    def sample(self, p, speed, course, h_acc=5.0):
        rng = self.rng
        lat, lon, alt = p
        if self.outliers_left > 0 and rng.random() < 0.0006:
            # GPS-Ausreißer: Sprung um ~250 m, schlechte Genauigkeit
            self.outliers_left -= 1
            lat, lon, _ = offset(p, rng.uniform(-250, 250), rng.uniform(-250, 250))
            h_acc = 65.0
        else:
            lat, lon, _ = offset(p, rng.gauss(0, h_acc * 0.5), rng.gauss(0, h_acc * 0.5))
        self.emit({
            "t": round(self.t, 2), "type": "location",
            "lat": round(lat, 7), "lon": round(lon, 7),
            "alt": round(alt + rng.gauss(0, 6.0), 1),
            "hAcc": round(h_acc, 1), "vAcc": round(rng.uniform(4, 10), 1),
            "speed": round(max(0.0, speed + rng.gauss(0, 0.35)), 2),
            "speedAcc": round(rng.uniform(0.3, 0.9), 2),
            "course": round(course, 1),
        })
        if self.t - self.last_alt_t >= 2.0:
            self.last_alt_t = self.t
            rel = alt - self.base_alt + rng.gauss(0, 0.12)
            pressure = 101.325 * math.exp(-alt / 8434.0)  # kPa, einfache barometrische Formel
            self.emit({"t": round(self.t, 2), "type": "altitude",
                       "rel": round(rel, 2), "pressure": round(pressure, 4)})

    def _track_truth(self, p, v, step):
        if self._true_prev is not None:
            n, e = local_vec(self._true_prev, p)
            self.true_distance += math.hypot(n, e)
            dz = p[2] - self._true_prev[2]
            if dz > 0:
                self.true_ascent += dz
            else:
                self.true_descent -= dz
        self._true_prev = p
        self.true_max_speed = max(self.true_max_speed, v)
        self.true_moving_time += step

    # --- Bausteine ---------------------------------------------------------
    def stand(self, seconds, kind, activity="stationary"):
        self._true_prev = self.pos
        self.truth(kind)
        self.activity(activity)
        end = self.t + seconds
        while self.t < end:
            jitter = offset(self.pos, self.rng.gauss(0, 1.5), self.rng.gauss(0, 1.5))
            self.sample(jitter, 0.2 if kind == "queue" else 0.0, 0.0, h_acc=8.0)
            self.t += 2.0

    def walk(self, target):
        self.truth("walk")
        self.activity("walking")
        self.travel(self.pos, target, lambda f: 1.3, step=2.0, turns=0)
        self.pos = target

    def lift(self, start, end, speed):
        self.truth("lift")
        self.activity("stationary", "medium")
        self.travel(start, end, lambda f: speed, step=2.0, turns=0, h_acc=6.0)
        self.pos = end

    def run(self, start, end, vmax, bumps=True):
        self.truth("run")
        self.activity("unknown", "low")
        rng = self.rng
        phase = rng.uniform(0, 6.28)

        def speed_at(f):
            ramp = min(1.0, f * 12.0, (1.0 - f) * 10.0)
            wave = 0.75 + 0.25 * math.sin(f * 37.0 + phase)
            return max(2.0, vmax * ramp * wave)

        def alt_bump(f):
            # kleiner Gegenhang in der Mitte (Ziehweg)
            return 12.0 * math.exp(-((f - 0.55) / 0.03) ** 2) if bumps else 0.0

        self.travel(start, end, speed_at, step=1.0, turns=18.0, alt_extra=alt_bump)
        self.pos = end

    def travel(self, a, b, speed_fn, step, turns, h_acc=5.0, alt_extra=lambda f: 0.0):
        north, east = local_vec(a, b)
        length = math.hypot(north, east)
        if length < 1:
            return
        un, ue = north / length, east / length   # Richtung
        pn, pe = -ue, un                         # quer dazu
        dist = 0.0
        while dist < length:
            f = dist / length
            v = speed_fn(f)
            lateral = turns * math.sin(dist / 45.0) if turns else 0.0
            n = un * dist + pn * lateral
            e = ue * dist + pe * lateral
            alt = a[2] + (b[2] - a[2]) * f + alt_extra(f)
            p = offset((a[0], a[1], alt), n, e)
            course = (bearing_deg(a, b) + (25.0 * math.cos(dist / 45.0) if turns else 0.0)) % 360.0
            self.sample(p, v, course, h_acc=h_acc)
            self._track_truth(p, v, step)
            dist += v * step
            self.t += step


def build(seed):
    d = Day(seed)
    d.pos = offset(VALLEY, -90.0, -120.0)   # Parkplatz/Hotel, 150 m vor der Talstation
    d.walk(VALLEY)
    d.stand(240, "queue")
    d.lift(VALLEY, IDALP, 6.0)            # Gondel ins Skigebiet
    d.stand(60, "pause", "walking")
    d.lift(IDALP, TOP, 5.0)               # Sessellift
    loops = [(TOP, IDALP, 17.0), (TOP, IDALP, 21.0)]
    for start, end, vmax in loops:
        d.run(start, end, vmax)
        d.stand(d.rng.uniform(60, 300), "queue")
        d.lift(IDALP, TOP, 5.0)
    d.run(TOP, IDALP, 19.0)
    d.stand(45 * 60, "pause")             # Mittagspause in der Hütte
    d.lift(IDALP, TOP_B, 5.0)
    d.run(TOP_B, IDALP, 23.0)
    d.stand(120, "queue")
    d.lift(IDALP, TOP, 5.0)
    d.run(TOP, IDALP, 18.0, bumps=False)
    d.run(IDALP, VALLEY, 16.0)            # Talabfahrt
    d.stand(120, "pause")
    return d


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--out", default="Skitracker/Resources/Replays/ischgl_synthetic_day.skireplay")
    args = ap.parse_args()
    d = build(args.seed)
    header = {
        "type": "header", "version": 1,
        "name": "Ischgl – synthetischer Skitag (Phase 0)",
        "startDate": datetime(2026, 1, 15, 8, 45, tzinfo=timezone.utc).isoformat().replace("+00:00", "Z"),
        "source": "synthetic", "seed": args.seed,
        "expected": {
            "distance": round(d.true_distance, 1),
            "ascent": round(d.true_ascent, 1),
            "descent": round(d.true_descent, 1),
            "maxSpeed": round(d.true_max_speed, 2),
            "movingTime": round(d.true_moving_time, 1),
            "runs": sum(1 for l in d.lines if '"kind":"run"' in l),
            "lifts": sum(1 for l in d.lines if '"kind":"lift"' in l),
        },
    }
    with open(args.out, "w", encoding="utf-8") as fh:
        fh.write(json.dumps(header, ensure_ascii=False, separators=(",", ":")) + "\n")
        fh.write("\n".join(d.lines) + "\n")
    runs = sum(1 for l in d.lines if '"kind":"run"' in l)
    lifts = sum(1 for l in d.lines if '"kind":"lift"' in l)
    print(f"{args.out}: {len(d.lines)} Ereignisse, {d.t / 3600:.1f} h, {runs} Abfahrten, {lifts} Liftfahrten")


if __name__ == "__main__":
    main()
