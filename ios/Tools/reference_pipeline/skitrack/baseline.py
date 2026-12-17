"""Baseline nur mit GNSS: Kalman-Filter mit konstanter Beschleunigung + RTS-Glättung.

Das ist der Maßstab, den die IMU-Fusion schlagen muss.
"""
from __future__ import annotations

import numpy as np
import pandas as pd

from .gnss import GnssMeas

CHI2_999 = {2: 13.816, 3: 16.266}


def gnss_baseline(g: GnssMeas, out_rate: float = 10.0, q_jerk: float = 60.0,
                  max_rejects: int = 5) -> pd.DataFrame:
    # Zeitpunkte: Ausgaberaster + Messzeitpunkte
    grid = np.arange(g.t[0], g.t[-1], 1.0 / out_rate)
    times = np.union1d(grid, g.t)
    meas_idx = {t: i for i, t in enumerate(g.t)}

    I3 = np.eye(3)
    x = np.zeros(9)
    x[0:3] = g.pos[0]
    P = np.diag([*(g.sig_pos[0] ** 2), 25, 25, 4, 9, 9, 4])
    Hp = np.hstack([I3, np.zeros((3, 6))])
    Hv = np.zeros((2, 9))
    Hv[0, 3] = Hv[1, 4] = 1

    n = len(times)
    xs_f, Ps_f, xs_p, Ps_p, Fs = (np.zeros((n, 9)), np.zeros((n, 9, 9)), np.zeros((n, 9)),
                                  np.zeros((n, 9, 9)), np.zeros((n, 9, 9)))
    rej = {"p": 0, "v": 0}
    stats = {"pos_rejected": 0, "pos_accepted": 0}

    def update(x, P, y, H, R, key):
        S = H @ P @ H.T + R
        nis = float(y @ np.linalg.solve(S, y))
        if nis > CHI2_999[len(y)] and rej[key] < max_rejects:
            rej[key] += 1
            if key == "p":
                stats["pos_rejected"] += 1
            return x, P
        rej[key] = 0
        if key == "p":
            stats["pos_accepted"] += 1
        K = P @ H.T @ np.linalg.inv(S)
        IKH = np.eye(9) - K @ H
        return x + K @ y, IKH @ P @ IKH.T + K @ R @ K.T

    t_prev = times[0]
    for k, t in enumerate(times):
        dt = t - t_prev
        F1 = np.array([[1, dt, dt * dt / 2], [0, 1, dt], [0, 0, 1]])
        Q1 = q_jerk * np.array([[dt ** 5 / 20, dt ** 4 / 8, dt ** 3 / 6],
                                [dt ** 4 / 8, dt ** 3 / 3, dt ** 2 / 2],
                                [dt ** 3 / 6, dt ** 2 / 2, dt]])
        F = np.kron(F1, I3)
        x = F @ x
        P = F @ P @ F.T + np.kron(Q1, I3)
        xs_p[k], Ps_p[k], Fs[k] = x, P, F
        i = meas_idx.get(t)
        if i is not None:
            x, P = update(x, P, g.pos[i] - x[0:3], Hp, np.diag(g.sig_pos[i] ** 2), "p")
            if g.has_vel[i]:
                x, P = update(x, P, g.vel[i] - x[3:5], Hv, g.cov_vel[i], "v")
        xs_f[k], Ps_f[k] = x, P
        t_prev = t

    # RTS
    xs, Ps = xs_f.copy(), Ps_f.copy()
    for k in range(n - 2, -1, -1):
        C = np.linalg.solve(Ps_p[k + 1], Fs[k + 1] @ Ps_f[k]).T
        xs[k] = xs_f[k] + C @ (xs[k + 1] - xs_p[k + 1])
        Ps[k] = Ps_f[k] + C @ (Ps[k + 1] - Ps_p[k + 1]) @ C.T

    df = pd.DataFrame({"t": times, "E": xs[:, 0], "N": xs[:, 1], "U": xs[:, 2],
                       "vE": xs[:, 3], "vN": xs[:, 4], "vU": xs[:, 5],
                       "sig_h": np.sqrt(Ps[:, 0, 0] + Ps[:, 1, 1])})
    df.attrs.update(stats)
    return df
