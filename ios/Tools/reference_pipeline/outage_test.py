"""Ausfalltest auf echten Daten: GNSS in Fenstern künstlich entfernen und messen, wie weit
ESKF und GNSS-Baseline von der Lösung mit vollem GNSS abweichen.

Aufruf:  python outage_test.py data/<session> [start1 start2 ...]
"""
from __future__ import annotations

import sys
from copy import copy

import numpy as np

from skitrack.baseline import gnss_baseline
from skitrack.eskf import run_eskf
from skitrack.gnss import prepare_fixes
from skitrack.io import load_session


def horizontal_speed_check(res):
    """Körpertempo: Handy-Geschwindigkeit über ~2 s gemittelt (Schritt-/Armpendeln heraus)."""
    sm = res.smoothed
    vh_avg = sm.speed_body_kmh.to_numpy() / 3.6
    g = res.gnss
    ok = ~np.isnan(g.speed)
    raw = np.interp(g.t[ok], sm.t, np.linalg.norm(sm[["vE", "vN", "vU"]].to_numpy(), axis=1))
    avg = np.interp(g.t[ok], sm.t, vh_avg)
    d_raw = raw - g.speed[ok]
    d_avg = avg - g.speed[ok]
    print("Tempo gegen GNSS-Doppler (km/h):")
    print(f"  Handy-Geschwindigkeit 3D, momentan:  RMS {3.6 * np.sqrt(np.mean(d_raw ** 2)):.2f}")
    print(f"  horizontal, 2 s gemittelt:           RMS {3.6 * np.sqrt(np.mean(d_avg ** 2)):.2f}, "
          f"mittlere Abw. {3.6 * np.mean(d_avg):+.2f}")


def main(path, starts):
    s = load_session(path)
    ref = run_eskf(s, verbose=False)
    frame = ref.frame
    horizontal_speed_check(ref)
    sm_ref = ref.smoothed
    print(f"\nReferenz: ESKF mit vollem GNSS. Yaw-Start {ref.yaw0_deg:.0f}°\n")
    print(f"{'Fenster':<16}{'ESKF geglättet':>16}{'ESKF vorwärts':>15}{'GNSS-Baseline':>15}   (max. horizontale Abweichung)")
    for dur in (10, 20, 30):
        for t0 in starts:
            t1 = t0 + dur
            s2 = copy(s)
            s2.streams = dict(s.streams)
            fix = s.streams["fix"]
            s2.streams["fix"] = fix[(fix.t < t0) | (fix.t > t1)].reset_index(drop=True)
            r = run_eskf(s2, frame=frame, verbose=False)
            base = gnss_baseline(prepare_fixes(s2.streams["fix"], frame))

            def maxdev(df):
                m = (df.t >= t0) & (df.t <= t1)
                E = np.interp(df.t[m], sm_ref.t, sm_ref.E)
                N = np.interp(df.t[m], sm_ref.t, sm_ref.N)
                return np.hypot(df.E[m] - E, df.N[m] - N).max()

            print(f"{t0:>4.0f}–{t1:<4.0f} s ({dur:>2} s){maxdev(r.smoothed):>13.1f} m{maxdev(r.forward):>13.1f} m"
                  f"{maxdev(base):>13.1f} m")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1], [float(x) for x in sys.argv[2:]] or [150.0, 400.0, 500.0])
