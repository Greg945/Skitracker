"""Vergleich „nur GPS“ gegen „GPS + Sensoren (ESKF)“ für eine Aufnahme → comparison.json.

Enthält
  - die rein GPS-basierte, geglättete Bahn (GNSS-Baseline)
  - Kennzahlen, wie weit beide auseinanderliegen
  - Ausfall-Demos: GPS in Fenstern künstlich entfernt, beide Verfahren neu gerechnet

Voraussetzung: run_fusion.py wurde ausgeführt (trajectory.csv = Referenz mit vollem GPS).
Aufruf:  python compare.py data/<session> [Ausfalldauer_s] [start1 start2 ...]
"""
from __future__ import annotations

import json
import sys
from copy import copy

import numpy as np
import pandas as pd

from skitrack.baseline import gnss_baseline
from skitrack.eskf import run_eskf
from skitrack.gnss import frame_from_fixes, prepare_fixes
from skitrack.io import load_session


def latlon(frame, df, step=1):
    d = df.iloc[::step]
    lat, lon, _ = frame.to_lla(d[["E", "N", "U"]].to_numpy())
    return np.round(lat, 7).tolist(), np.round(lon, 7).tolist()


def dev(df, ref, t0, t1):
    m = (df.t >= t0) & (df.t <= t1)
    E = np.interp(df.t[m], ref.t, ref.E)
    N = np.interp(df.t[m], ref.t, ref.N)
    return float(np.hypot(df.E[m] - E, df.N[m] - N).max())


def main(path, dur=30.0, starts=(150.0, 400.0, 500.0)):
    s = load_session(path)
    ref = pd.read_csv(s.path / "trajectory.csv")
    frame = frame_from_fixes(s["fix"])
    gm = prepare_fixes(s["fix"], frame)

    base = gnss_baseline(gm)
    m = (base.t >= ref.t.iloc[0]) & (base.t <= ref.t.iloc[-1])
    d = np.hypot(base.E[m] - np.interp(base.t[m], ref.t, ref.E), base.N[m] - np.interp(base.t[m], ref.t, ref.N))
    blat, blon = latlon(frame, base, step=2)

    # Tempo-Unruhe: Sprung von Sekunde zu Sekunde (rein GPS vs. ESKF-Körpertempo)
    g_speed = gm.speed[~np.isnan(gm.speed)] * 3.6
    e_speed = np.interp(gm.t, ref.t, ref.speed_body_kmh)[~np.isnan(gm.speed)]

    out = {
        "baseline": {"lat": blat, "lon": blon},
        "full": {
            "dist_median": float(np.median(d)), "dist_p95": float(np.percentile(d, 95)), "dist_max": float(d.max()),
            "speed_jitter_gps": float(np.median(np.abs(np.diff(g_speed)))),
            "speed_jitter_eskf": float(np.median(np.abs(np.diff(e_speed)))),
        },
        "demos": [],
    }
    print(f"Abstand ESKF ↔ nur GPS (volles GPS): median {np.median(d):.2f} m, p95 {np.percentile(d, 95):.2f} m, "
          f"max {d.max():.2f} m")

    fix = s["fix"]
    for t0 in starts:
        t1 = t0 + dur
        s2 = copy(s)
        s2.streams = dict(s.streams)
        s2.streams["fix"] = fix[(fix.t < t0) | (fix.t > t1)].reset_index(drop=True)
        r = run_eskf(s2, frame=frame, verbose=False)
        b2 = gnss_baseline(prepare_fixes(s2.streams["fix"], frame))
        w0, w1 = t0 - 8, t1 + 8
        es = r.smoothed[(r.smoothed.t >= w0) & (r.smoothed.t <= w1)]
        bs = b2[(b2.t >= w0) & (b2.t <= w1)]
        removed = fix[(fix.t >= t0) & (fix.t <= t1)].dropna(subset=["lat", "lon"])
        demo = {
            "t0": t0, "t1": t1,
            "eskf": dict(zip(("lat", "lon"), latlon(frame, es, step=20))),
            "gps": dict(zip(("lat", "lon"), latlon(frame, bs, step=2))),
            "removed": removed[["lat", "lon"]].round(7).to_numpy().tolist(),
            "err_eskf": dev(r.smoothed, ref, t0, t1), "err_gps": dev(b2, ref, t0, t1),
        }
        out["demos"].append(demo)
        print(f"Ausfall {t0:.0f}–{t1:.0f} s: GPS + Sensoren max {demo['err_eskf']:.1f} m, nur GPS max {demo['err_gps']:.1f} m")

    (s.path / "comparison.json").write_text(json.dumps(out), encoding="utf-8")
    print(f"Gespeichert: {s.path / 'comparison.json'}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    args = [float(x) for x in sys.argv[2:]]
    main(sys.argv[1], *( [args[0], tuple(args[1:]) or (150.0, 400.0, 500.0)] if args else []))
