"""Vergleich auf simulierter Abfahrt: rohes GNSS vs. GNSS-Baseline vs. ESKF (vorwärts / geglättet).

Aufruf:  python eval_sim.py [seed]
"""
from __future__ import annotations

import sys
import time
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from skitrack.baseline import gnss_baseline
from skitrack.eskf import run_eskf
from skitrack.gnss import prepare_fixes
from skitrack.rot import so3_log
from skitrack.sim import simulate


def errors(name, t, E, N, U, vE, vN, truth, t_from, outage):
    m = t >= t_from
    t, E, N, U, vE, vN = t[m], E[m], N[m], U[m], vE[m], vN[m]
    p, v = truth.at(t)
    eh = np.hypot(E - p[:, 0], N - p[:, 1])
    ev = np.abs(U - p[:, 2])
    es = np.abs(np.hypot(vE, vN) - np.hypot(v[:, 0], v[:, 1])) if vE is not None else np.full_like(eh, np.nan)
    o = (t >= outage[0]) & (t <= outage[1])
    return {"Methode": name, "hor RMS": np.sqrt(np.mean(eh ** 2)),
            "RMS o. Ausf": np.sqrt(np.mean(eh[~o] ** 2)), "hor p95": np.percentile(eh, 95),
            "hor max": eh.max(), "vert RMS": np.sqrt(np.mean(ev ** 2)),
            "Tempo RMS": np.sqrt(np.nanmean(es ** 2)) if vE is not None else np.nan,
            "Ausfall max": eh[o].max() if o.any() else np.nan}


def main(seed: int = 1):
    sess, truth = simulate(seed=seed)
    frame = truth.frame
    gm = prepare_fixes(sess["fix"], frame)
    t_from = 5.0

    t0 = time.time()
    base = gnss_baseline(gm)
    t1 = time.time()
    res = run_eskf(sess, frame=frame)
    t2 = time.time()
    print(f"Rechenzeit: Baseline {t1 - t0:.1f} s, ESKF {t2 - t1:.1f} s (für {sess['acc']['t'].iloc[-1]:.0f} s Daten)\n")

    rows = [
        errors("GNSS roh", gm.t, gm.pos[:, 0], gm.pos[:, 1], gm.pos[:, 2], gm.vel[:, 0], gm.vel[:, 1],
               truth, t_from, truth.outage),
        errors("GNSS-Baseline (RTS)", base.t.values, base.E.values, base.N.values, base.U.values,
               base.vE.values, base.vN.values, truth, t_from, truth.outage),
    ]
    for name, df in (("ESKF vorwärts", res.forward), ("ESKF geglättet", res.smoothed)):
        rows.append(errors(name, df.t.values, df.E.values, df.N.values, df.U.values, df.vE.values,
                           df.vN.values, truth, t_from, truth.outage))

    hdr = (f"{'Methode':<22}{'hor RMS':>9}{'o.Ausfall':>10}{'hor p95':>9}{'hor max':>9}{'vert RMS':>10}"
           f"{'Tempo RMS':>11}{'Ausfall max':>13}")
    print(hdr)
    print("-" * len(hdr))
    for r in rows:
        print(f"{r['Methode']:<22}{r['hor RMS']:>8.2f}m{r['RMS o. Ausf']:>9.2f}m{r['hor p95']:>8.2f}m{r['hor max']:>8.2f}m"
              f"{r['vert RMS']:>9.2f}m{r['Tempo RMS']:>9.2f}m/s{r['Ausfall max']:>12.2f}m")

    # Lage und Bias
    sm = res.smoothed
    idx = np.searchsorted(truth.t, sm.t.values).clip(0, len(truth.t) - 1)
    from skitrack.rot import rot_zyx
    att_err = []
    for k in range(0, len(sm), 50):
        Rt = truth.R[idx[k]]
        Re = rot_zyx(*np.radians(sm.loc[k, ["roll_deg", "pitch_deg", "yaw_deg"]].to_numpy(float)))
        att_err.append(np.degrees(np.linalg.norm(so3_log(Rt.T @ Re))))
    print(f"\nLagefehler geglättet: median {np.median(att_err):.2f}°, max {np.max(att_err):.2f}°")
    print(f"Yaw-Startwert gewählt: {res.yaw0_deg:.0f}°")
    print("Acc-Bias  wahr", truth.acc_bias, " geschätzt", sm[["ba_x", "ba_y", "ba_z"]].iloc[-1].round(3).to_numpy())
    print("Gyro-Bias wahr", truth.gyro_bias, " geschätzt", sm[["bg_x", "bg_y", "bg_z"]].iloc[-1].round(4).to_numpy())

    # Plot
    fig, ax = plt.subplots(1, 2, figsize=(16, 7))
    a = ax[0]
    a.plot(truth.pos[:, 0], truth.pos[:, 1], "k-", lw=2.5, label="Wahrheit")
    a.plot(gm.pos[:, 0], gm.pos[:, 1], "o", ms=3, color="tab:red", label="GNSS roh")
    a.plot(base.E, base.N, "-", color="tab:orange", lw=1.2, label="GNSS-Baseline")
    a.plot(sm.E, sm.N, "-", color="tab:blue", lw=1.2, label="ESKF geglättet")
    a.set_aspect("equal"); a.legend(); a.set_xlabel("Ost [m]"); a.set_ylabel("Nord [m]")
    a.set_title("Simulierte Abfahrt (Ausschnitt)")
    a.set_xlim(-260, 0); a.set_ylim(-620, -300)
    b = ax[1]
    for name, df, col in (("GNSS-Baseline", base, "tab:orange"), ("ESKF vorwärts", res.forward, "tab:green"),
                          ("ESKF geglättet", sm, "tab:blue")):
        p, _ = truth.at(df.t.values)
        b.plot(df.t, np.hypot(df.E - p[:, 0], df.N - p[:, 1]), color=col, lw=1, label=name)
    p, _ = truth.at(gm.t)
    b.plot(gm.t, np.hypot(gm.pos[:, 0] - p[:, 0], gm.pos[:, 1] - p[:, 1]), "o", ms=3, color="tab:red", label="GNSS roh")
    b.axvspan(*truth.outage, color="grey", alpha=0.2, label="GNSS-Ausfall")
    b.set_ylim(0, 15); b.set_xlabel("t [s]"); b.set_ylabel("horizontaler Fehler [m]"); b.legend()
    b.set_title("Fehler über der Zeit")
    fig.tight_layout()
    out = Path(__file__).parent / "data" / f"sim_eval_seed{seed}.png"
    out.parent.mkdir(exist_ok=True)
    fig.savefig(out, dpi=110)
    print(f"\nPlot: {out}")


if __name__ == "__main__":
    main(int(sys.argv[1]) if len(sys.argv) > 1 else 1)
