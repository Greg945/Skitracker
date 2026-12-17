"""GNSS-Fixes → Messungen im lokalen ENU-System mit Unsicherheiten."""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np
import pandas as pd

from .geo import LocalFrame


@dataclass
class GnssMeas:
    t: np.ndarray          # (n,) s
    pos: np.ndarray        # (n,3) ENU, m
    sig_pos: np.ndarray    # (n,3) 1σ je Achse, m
    vel: np.ndarray        # (n,2) vE, vN, m/s
    cov_vel: np.ndarray    # (n,2,2)
    has_vel: np.ndarray    # (n,) bool
    speed: np.ndarray      # (n,) m/s (NaN wenn unbekannt)

    def __len__(self) -> int:
        return len(self.t)


def frame_from_fixes(fix: pd.DataFrame) -> LocalFrame:
    f = fix.dropna(subset=["lat", "lon"])
    if f.empty:
        raise ValueError("Keine GNSS-Fixes in der Aufnahme")
    alt = f["alt_m"].dropna()
    return LocalFrame(f["lat"].iloc[0], f["lon"].iloc[0], float(alt.median()) if len(alt) else 0.0)


def prepare_fixes(fix: pd.DataFrame, frame: LocalFrame, min_bearing_speed: float = 1.0) -> GnssMeas:
    f = fix.dropna(subset=["lat", "lon"]).sort_values("t")
    n = len(f)
    alt = f["alt_m"].fillna(frame.h0).to_numpy(float)
    pos = frame.to_enu(f["lat"].to_numpy(float), f["lon"].to_numpy(float), alt)

    hacc = f["hacc_m"].to_numpy(float)
    hacc = np.clip(np.where(np.isnan(hacc), 15.0, hacc), 1.0, None)
    vacc = f["vacc_m"].to_numpy(float)
    vacc = np.clip(np.where(np.isnan(vacc), 2.5 * hacc, vacc), 1.5, None)
    sig = np.column_stack([hacc, hacc, vacc])

    speed = f["speed_mps"].to_numpy(float)
    sacc = f["sacc_mps"].to_numpy(float)
    sacc = np.clip(np.where(np.isnan(sacc), 0.5, sacc), 0.1, None)
    brg = f["bearing_deg"].to_numpy(float)
    bacc = f["bacc_deg"].to_numpy(float)
    bacc = np.clip(np.where(np.isnan(bacc), 15.0, bacc), 1.0, None)

    vel = np.zeros((n, 2))
    cov = np.tile(np.eye(2), (n, 1, 1))
    has = np.zeros(n, bool)
    for k in range(n):
        s = speed[k]
        if np.isnan(s):
            continue
        if s >= min_bearing_speed and not np.isnan(brg[k]):
            b = np.radians(brg[k])
            u = np.array([np.sin(b), np.cos(b)])          # Fahrtrichtung (E, N)
            w = np.array([np.cos(b), -np.sin(b)])         # quer dazu
            vel[k] = s * u
            cov[k] = sacc[k] ** 2 * np.outer(u, u) + (s * np.radians(bacc[k])) ** 2 * np.outer(w, w)
            has[k] = True
        elif s < min_bearing_speed:
            # Richtung unbekannt, aber Tempo klein → v ≈ 0 mit passender Unsicherheit
            cov[k] = (s + sacc[k]) ** 2 * np.eye(2)
            has[k] = True

    return GnssMeas(t=f["t"].to_numpy(float), pos=pos, sig_pos=sig, vel=vel, cov_vel=cov,
                    has_vel=has, speed=speed)
