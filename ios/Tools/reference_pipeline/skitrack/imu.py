"""IMU-Vorverarbeitung: gemeinsames Zeitraster, Mittelung, Stillstandserkennung."""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np
import pandas as pd


@dataclass
class ImuData:
    """IMU auf festem Raster (z. B. 100 Hz). Neben Mittelwerten enthält jedes Intervall die
    exakt aus den Rohdaten (~500 Hz) vorintegrierten Inkremente – frei von Coning-/Sculling-
    Fehlern, die beim bloßen Mitteln von Drehrate und Beschleunigung entstehen."""
    edges: np.ndarray   # Intervallgrenzen (n+1), Sekunden
    acc: np.ndarray     # (n,3) mittlere spezifische Kraft (Körper), m/s²
    gyro: np.ndarray    # (n,3) mittlere Drehrate, rad/s
    dtheta: np.ndarray  # (n,3) Rotationsvektor des Intervalls (ΔR = Exp(dtheta))
    dv: np.ndarray      # (n,3) Geschwindigkeitsinkrement im Körpersystem am Intervallanfang
    dp: np.ndarray      # (n,3) Weginkrement (doppelt integriert) im selben System

    @property
    def rate(self) -> float:
        return 1.0 / float(np.median(np.diff(self.edges)))

    def __len__(self) -> int:
        return len(self.acc)


def block_average(t: np.ndarray, x: np.ndarray, edges: np.ndarray) -> np.ndarray:
    """Exakter Mittelwert des (linear interpolierten) Signals je Intervall.
    Funktioniert mit unregelmäßigen Abtastzeiten und erhält Geschwindigkeits-/Winkelinkremente."""
    cum = np.concatenate([np.zeros((1, x.shape[1])),
                          np.cumsum(0.5 * (x[1:] + x[:-1]) * np.diff(t)[:, None], axis=0)])
    integ = np.stack([np.interp(edges, t, cum[:, k]) for k in range(x.shape[1])], axis=1)
    return np.diff(integ, axis=0) / np.diff(edges)[:, None]


def prepare_imu(session, rate: float = 100.0) -> ImuData:
    a, g = session["acc"], session["gyro"]
    ta, tg = a["t"].to_numpy(float), g["t"].to_numpy(float)
    start, end = max(ta[0], tg[0]), min(ta[-1], tg[-1])
    edges = np.arange(start, end, 1.0 / rate)
    n = len(edges) - 1
    raw_rate = (len(ta) - 1) / (ta[-1] - ta[0])
    m = max(1, int(round(raw_rate / rate)))          # Teilschritte je Intervall (~Rohdatenrate)

    # Teilintervall-Mittelwerte auf feinem Raster (n*m)
    fine = np.linspace(edges[0], edges[-1], n * m + 1)
    f_sub = block_average(ta, a[["x", "y", "z"]].to_numpy(float), fine).reshape(n, m, 3)
    w_sub = block_average(tg, g[["x", "y", "z"]].to_numpy(float), fine).reshape(n, m, 3)

    # Preintegration, vektorisiert über alle Intervalle (Mittelpunktregel je Teilschritt)
    from .rot import so3_exp_batch, so3_log_batch
    h = np.diff(edges)[:, None] / m
    dR = np.tile(np.eye(3), (n, 1, 1))
    dv = np.zeros((n, 3))
    dp = np.zeros((n, 3))
    for k in range(m):
        w = w_sub[:, k] * h
        a_k = np.einsum("nij,nj->ni", dR @ so3_exp_batch(0.5 * w), f_sub[:, k])
        dp += dv * h + 0.5 * a_k * h * h
        dv += a_k * h
        dR = dR @ so3_exp_batch(w)
    return ImuData(edges=edges, acc=f_sub.mean(axis=1), gyro=w_sub.mean(axis=1),
                   dtheta=so3_log_batch(dR), dv=dv, dp=dp)


def runs(mask: np.ndarray) -> list[tuple[int, int]]:
    """Zusammenhängende True-Bereiche als (start, ende_exklusiv)."""
    m = np.concatenate([[0], np.asarray(mask, int), [0]])
    d = np.diff(m)
    return list(zip(np.flatnonzero(d == 1), np.flatnonzero(d == -1)))


def detect_static(imu: ImuData, win_s: float = 0.5, acc_std: float = 0.2,
                  gyro_max: float = 0.12, min_dur_s: float = 0.5) -> np.ndarray:
    """Stillstand: geringe Streuung von |a| und kleine Drehrate über ein Fenster (SHOE-ähnlich)."""
    n = max(3, int(round(win_s * imu.rate)))
    an = pd.Series(np.linalg.norm(imu.acc, axis=1))
    gn = pd.Series(np.linalg.norm(imu.gyro, axis=1))
    s = an.rolling(n, center=True, min_periods=2).std().to_numpy()
    gm = gn.rolling(n, center=True, min_periods=1).mean().to_numpy()
    static = (s < acc_std) & (gm < gyro_max)
    min_len = int(min_dur_s * imu.rate)
    for a, b in runs(static):
        if b - a < min_len:
            static[a:b] = False
    return static
