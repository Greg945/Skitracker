"""WGS84-Koordinaten und lokales ENU-System (Ost, Nord, Oben)."""
from __future__ import annotations

import numpy as np

A = 6378137.0
F = 1 / 298.257223563
E2 = F * (2 - F)


def lla_to_ecef(lat, lon, h):
    lat = np.radians(lat)
    lon = np.radians(lon)
    s, c = np.sin(lat), np.cos(lat)
    n = A / np.sqrt(1 - E2 * s * s)
    return np.stack([(n + h) * c * np.cos(lon), (n + h) * c * np.sin(lon), (n * (1 - E2) + h) * s], axis=-1)


def ecef_to_lla(xyz):
    xyz = np.asarray(xyz, float)
    x, y, z = xyz[..., 0], xyz[..., 1], xyz[..., 2]
    lon = np.arctan2(y, x)
    p = np.hypot(x, y)
    lat = np.arctan2(z, p * (1 - E2))
    for _ in range(6):
        s = np.sin(lat)
        n = A / np.sqrt(1 - E2 * s * s)
        h = p / np.cos(lat) - n
        lat = np.arctan2(z, p * (1 - E2 * n / (n + h)))
    s = np.sin(lat)
    n = A / np.sqrt(1 - E2 * s * s)
    h = p / np.cos(lat) - n
    return np.degrees(lat), np.degrees(lon), h


class LocalFrame:
    """Tangentialebene am Ursprung (lat0, lon0, h0). Achsen: E, N, U in Metern."""

    def __init__(self, lat0: float, lon0: float, h0: float):
        self.lat0, self.lon0, self.h0 = float(lat0), float(lon0), float(h0)
        self.origin = lla_to_ecef(self.lat0, self.lon0, self.h0)
        la, lo = np.radians(self.lat0), np.radians(self.lon0)
        self.M = np.array([
            [-np.sin(lo), np.cos(lo), 0.0],
            [-np.sin(la) * np.cos(lo), -np.sin(la) * np.sin(lo), np.cos(la)],
            [np.cos(la) * np.cos(lo), np.cos(la) * np.sin(lo), np.sin(la)],
        ])

    def to_enu(self, lat, lon, h) -> np.ndarray:
        return (lla_to_ecef(lat, lon, h) - self.origin) @ self.M.T

    def to_lla(self, enu):
        return ecef_to_lla(np.asarray(enu, float) @ self.M + self.origin)


def normal_gravity(lat_deg: float, h: float) -> float:
    """Normalschwere (Somigliana) mit Freiluft-Korrektur, m/s²."""
    s2 = np.sin(np.radians(lat_deg)) ** 2
    g0 = 9.7803253359 * (1 + 0.00193185265241 * s2) / np.sqrt(1 - 0.00669437999013 * s2)
    return float(g0 - 3.086e-6 * h)
