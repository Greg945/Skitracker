"""Simulierte Abfahrt mit bekannter Wahrheit – zum Testen der Fusion ohne Schnee.

Szenario: Stillstand → Abfahrt mit Kurzschwüngen am 17°-Hang → Stillstand.
Handy aufrecht in der Brusttasche (y = oben, Display nach vorn), Oberkörper
dreht nur teilweise mit, lehnt sich in die Kurve. IMU 500 Hz mit Bias, Rauschen
und Vibration; GNSS 1 Hz mit korreliertem Fehler, Ausfall und Ausreißern.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np
import pandas as pd

from .geo import LocalFrame, normal_gravity
from .io import Session
from .rot import so3_log


@dataclass
class SimTruth:
    frame: LocalFrame
    t: np.ndarray
    pos: np.ndarray   # ENU
    vel: np.ndarray
    R: np.ndarray     # (n,3,3) Handy → ENU
    acc_bias: np.ndarray
    gyro_bias: np.ndarray
    outage: tuple[float, float]

    def at(self, t: np.ndarray):
        p = np.column_stack([np.interp(t, self.t, self.pos[:, k]) for k in range(3)])
        v = np.column_stack([np.interp(t, self.t, self.vel[:, k]) for k in range(3)])
        return p, v


def _smooth(x):
    x = np.clip(x, 0, 1)
    return x ** 3 * (10 - 15 * x + 6 * x * x)


def simulate(seed: int = 1, t_static0: float = 20.0, t_run: float = 120.0, t_static1: float = 10.0,
             vmax: float = 12.0, outage=(70.0, 80.0), outliers=((40, (25, 0, 0)), (95, (0, -30, 5))),
             origin=(47.05, 11.0, 2100.0), sensor_errors: bool = True) -> tuple[Session, SimTruth]:
    rng = np.random.default_rng(seed)
    rate = 500.0
    dt = 1 / rate
    T = t_static0 + t_run + t_static1
    t = np.arange(0, T, dt)
    n = len(t)
    frame = LocalFrame(*origin)
    g = normal_gravity(origin[0], origin[2])

    # --- Bahn ---------------------------------------------------------------
    vs = vmax * _smooth((t - t_static0) / 12) * _smooth((t_static0 + t_run - t) / 8)
    s = np.cumsum(vs) * dt
    lam = 50.0                                   # Schwung-Wellenlänge (m) → ~1,2 g quer
    amp = 5.0 * _smooth(s / 30)
    y_lat = amp * np.sin(2 * np.pi * s / lam)
    az = np.radians(200.0)                       # Falllinie (Azimut von Nord)
    d_fall = np.array([np.sin(az), np.cos(az)])
    d_lat = np.array([np.cos(az), -np.sin(az)])
    E = s * d_fall[0] + y_lat * d_lat[0]
    N = s * d_fall[1] + y_lat * d_lat[1]
    U = -s * np.tan(np.radians(17)) + 3 * np.sin(s / 50)
    pos = np.column_stack([E, N, U])
    vel = np.gradient(pos, dt, axis=0)
    acc = np.gradient(vel, dt, axis=0)

    # --- Lage des Handys ----------------------------------------------------
    speed_h = np.hypot(vel[:, 0], vel[:, 1])
    psi_v = np.arctan2(vel[:, 0], vel[:, 1])
    dev = np.angle(np.exp(1j * (psi_v - az)))
    w = _smooth(speed_h / 2)
    psi_t = az + 0.35 * dev * w                  # Oberkörper dreht nur teilweise mit
    fwd = np.column_stack([np.sin(psi_t), np.cos(psi_t), np.zeros(n)])
    right = np.column_stack([np.cos(psi_t), -np.sin(psi_t), np.zeros(n)])
    up = np.tile([0.0, 0.0, 1.0], (n, 1))
    a_lat = np.sum(acc * right, axis=1)
    phi = 0.6 * np.arctan2(a_lat, g)             # in die Kurve lehnen
    theta = np.radians(12) * w + np.radians(3) * np.sin(2 * np.pi * 0.7 * t) * w
    u1 = np.cos(theta)[:, None] * up + np.sin(theta)[:, None] * fwd
    f1 = np.cos(theta)[:, None] * fwd - np.sin(theta)[:, None] * up
    u2 = np.cos(phi)[:, None] * u1 + np.sin(phi)[:, None] * right
    r2 = np.cos(phi)[:, None] * right - np.sin(phi)[:, None] * u1
    R = np.stack([-r2, u2, f1], axis=2)          # Spalten = Handy-x, -y, -z in ENU

    w_half = np.array([so3_log(R[k].T @ R[k + 1]) for k in range(n - 1)]) * rate
    omega = np.empty((n, 3))
    omega[1:-1] = 0.5 * (w_half[:-1] + w_half[1:])
    omega[0], omega[-1] = w_half[0], w_half[-1]
    f_n = acc + np.array([0, 0, g])
    f_b = np.einsum("nji,nj->ni", R, f_n)        # R^T f

    # --- Sensorfehler -------------------------------------------------------
    k_err = 1.0 if sensor_errors else 0.0
    ba = np.array([0.06, -0.09, 0.12]) * k_err
    bg = np.array([0.012, -0.007, 0.009]) * k_err
    vib = (speed_h / vmax)[:, None] * k_err
    acc_m = f_b + ba + k_err * rng.normal(0, 0.02, (n, 3)) + vib * rng.normal(0, 1.0, (n, 3))
    gyr_m = omega + bg + k_err * rng.normal(0, 0.002, (n, 3)) + vib * rng.normal(0, 0.12, (n, 3))
    t_ns = np.round(t * 1e9).astype(np.int64)

    def imu_df(x):
        return pd.DataFrame({"t_ns": t_ns, "x": x[:, 0], "y": x[:, 1], "z": x[:, 2],
                             "bx": 0.0, "by": 0.0, "bz": 0.0, "acc": 3, "t": t})

    # --- GNSS ---------------------------------------------------------------
    tf = np.arange(4.3, T, 1.0)
    tf = tf[(tf < outage[0]) | (tf > outage[1])]
    m = len(tf)
    p_true = np.column_stack([np.interp(tf, t, pos[:, k]) for k in range(3)])
    v_true = np.column_stack([np.interp(tf, t, vel[:, k]) for k in range(3)])
    phi_gm = np.exp(-1.0 / 20.0)
    sig_gm = np.array([2.0, 2.0, 4.0])
    e = np.zeros((m, 3))
    e[0] = rng.normal(0, sig_gm)
    for k in range(1, m):
        e[k] = phi_gm * e[k - 1] + np.sqrt(1 - phi_gm ** 2) * rng.normal(0, sig_gm)
    e += rng.normal(0, [0.7, 0.7, 1.5], (m, 3))
    for t_out, off in outliers:
        e[np.argmin(np.abs(tf - t_out))] += off
    lat, lon, alt = frame.to_lla(p_true + e)
    sp_true = np.hypot(v_true[:, 0], v_true[:, 1])
    speed = np.clip(sp_true + rng.normal(0, 0.15, m), 0, None)
    bacc = np.minimum(np.degrees(0.3 / np.maximum(speed, 0.3)), 60)
    bearing = np.degrees(np.arctan2(v_true[:, 0], v_true[:, 1])) % 360 + rng.normal(0, 1, m) * bacc
    bearing = np.where(speed < 0.3, np.nan, bearing % 360)
    fix = pd.DataFrame({
        "t_ns": np.round(tf * 1e9).astype(np.int64), "utc_ms": 0, "lat": lat, "lon": lon, "alt_m": alt,
        "hacc_m": 3.0 + rng.random(m), "vacc_m": 6.0, "speed_mps": speed, "sacc_mps": 0.3,
        "bearing_deg": bearing, "bacc_deg": 1.5 * bacc, "msl_alt_m": np.nan, "msl_acc_m": np.nan,
        "sats": 14, "provider": "gps", "t": tf,
    })
    events = pd.DataFrame({"t_ns": [0, int(t_static0 * 1e9), int((t_static0 + t_run) * 1e9)],
                           "utc_ms": 0, "label": ["session_start", "run_start", "run_end"]})
    events["t"] = events["t_ns"] / 1e9

    sess = Session(path=Path("sim"), meta={"start_elapsed_ns": 0, "device": {"model": "Simulation"}},
                   streams={"acc": imu_df(acc_m), "gyro": imu_df(gyr_m), "fix": fix, "events": events})
    truth = SimTruth(frame=frame, t=t, pos=pos, vel=vel, R=R, acc_bias=ba, gyro_bias=bg,
                     outage=(float(outage[0]), float(outage[1])))
    return sess, truth
