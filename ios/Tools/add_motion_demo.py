#!/usr/bin/env python3
"""Macht aus einem Replay eine Technik-Demo: fügt während der Abfahrten Bewegungssensor-Werte
(Kurven, G-Kraft, Sprünge) im Format von `MotionReading` hinzu. Nur Standardbibliothek, Seed fest.

Aufruf:
  python3 Tools/add_motion_demo.py Skitracker/Resources/Replays/ischgl_real_day.skireplay \
      Skitracker/Resources/Replays/ischgl_technique_demo.skireplay
"""
import json
import math
import random
import sys

src, dst = sys.argv[1], sys.argv[2]
rng = random.Random(42)
lines = [json.loads(l) for l in open(src, encoding="utf-8") if l.strip()]
header, records = lines[0], lines[1:]
header["name"] = "Ischgl – Technik-Demo (synthetisch)"

truth = [(r["t"], r["kind"]) for r in records if r["type"] == "truth"]
def kind_at(t):
    k = None
    for start, kind in truth:
        if start <= t:
            k = kind
    return k

out = []
run_index = -1
last_kind = None
run_start = 0
for r in records:
    out.append(r)
    if r["type"] != "location":
        continue
    t = r["t"]
    kind = kind_at(t)
    if kind == "run" and last_kind != "run":
        run_index += 1
        run_start = t
        period = rng.uniform(2.4, 4.0)          # Sekunden pro Schwungpaar
        amplitude = rng.uniform(0.35, 0.75)     # rad/s
        jumps = {round(run_start + rng.uniform(40, 200)): rng.uniform(0.35, 0.9) for _ in range(2)}
    last_kind = kind
    if kind != "run":
        continue
    # Eine Sekunde Sensorwerte nach diesem Punkt
    phase = lambda x: math.sin(2 * math.pi * (x - run_start) / period)
    samples = [phase(t + k / 25) for k in range(25)]
    peak = max(samples, key=abs) * amplitude * rng.uniform(0.85, 1.15)
    switches = sum(1 for a, b in zip(samples, samples[1:]) if (a < 0) != (b < 0))
    air = jumps.get(round(t), 0)
    lean_g = abs(peak) * (r.get("speed") or 10) / 9.81
    out.append({
        "t": round(t + 0.5, 2), "type": "motion",
        "peak": round(0.3 + rng.random() * 0.4 + (1.5 if air else 0), 3),
        "rms": round(0.15 + rng.random() * 0.1, 3), "rot": round(abs(peak) + 0.3, 3), "n": 25,
        "yaw": round(peak, 3), "turns": switches,
        "maxG": round(max(1.0, math.hypot(1, lean_g) + rng.uniform(0, 0.1) + (1.2 if air else 0)), 3),
        "minG": round(0.05 if air else 0.7 + rng.uniform(0, 0.2), 3),
        "air": round(air, 2),
    })

with open(dst, "w", encoding="utf-8") as f:
    for r in [header] + out:
        f.write(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n")
print(dst, sum(1 for r in out if r["type"] == "motion"), "Bewegungswerte,", run_index + 1, "Abfahrten")
