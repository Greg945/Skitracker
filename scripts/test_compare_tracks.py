#!/usr/bin/env python3
"""Tests for compare_tracks.py with synthetic recordings of one day:  python3 scripts/test_compare_tracks.py"""
import base64
import json
import random
import struct
import tempfile
import unittest
import zipfile
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

import compare_tracks as ct

ZONE = ZoneInfo("Europe/Vienna")
START = datetime(2026, 12, 27, 10, 0, tzinfo=ZONE).timestamp()


def true_altitude(t):
    """Lift 600 s from 2300 to 2800 m, 120 s at the top, run 400 s, 120 s in the valley."""
    c = t % 1240
    if c < 600:
        return 2300 + 500 * c / 600
    if c < 720:
        return 2800
    return max(2300, 2800 - 500 * (c - 720) / 400)


def backup(offset=0.0):
    data = b"\x04"
    for t in range(4960):
        h = true_altitude(t) + offset
        data += struct.pack("<dddfffffB", START + t - ct.APPLE_EPOCH, 47, 10.3, h, 10, 5, h, 4, 1)
    return json.dumps({"version": 1, "days": [{"points": base64.b64encode(data).decode()}]})


def sensor_logger(path, msl, scale=1.0, restart=None):
    rnd = random.Random(1)
    loc = ["time,seconds_elapsed,altitude,verticalAccuracy,speed,speedAccuracy" + (",altitudeAboveMeanSeaLevel" if msl else "")]
    bar = ["time,seconds_elapsed,relativeAltitude,pressure"]
    zero = 0.0
    for t in range(4960):
        ns, h = int((START + t) * 1e9), true_altitude(t)
        if t == restart:
            zero = (h - 2300) * scale
        loc.append(f"{ns},{t},{h + 49.6 + rnd.gauss(0, 2):.2f},{10 if t % 4 == 0 else 5},10,0.5" + (f",{h:.2f}" if msl else ""))
        bar.append(f"{ns},{t},{(h - 2300) * scale - zero:.2f},760")
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("Location.csv", "\n".join(loc))
        z.writestr("Barometer.csv", "\n".join(bar))


class CompareTracksTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.stations = self.dir / "stations.csv"
        self.stations.write_text("time;name;altitude\n10:11;Top;2800\n10:19:40;Valley;2300\n10:31:40;Top;2800\n10:40:20;Valley;2300\n")

    def report(self, *tracks):
        lines = []
        ct.report(list(tracks), ct.read_stations(self.stations, datetime(2026, 12, 27), ZONE), ZONE, lines.append)
        return "\n".join(lines)

    def test_backup_matches_the_truth(self):
        text = self.report(ct.read_backup("App", backup()))
        self.assertIn("up 2000 m, down 2000 m, highest 2800 m, lowest 2300 m", text)
        self.assertIn("App, shown: mean +0.0, spread 0.0", text)
        self.assertNotIn("ellipsoid", text)

    def test_missing_geoid_correction_is_named(self):
        text = self.report(ct.read_backup("App", backup(49.6)))
        self.assertIn("mean +49.6", text)
        self.assertIn("ellipsoid height", text)

    def test_sensor_logger_sea_level_and_conversion(self):
        for msl in (True, False):
            path = self.dir / f"{msl}.zip"
            sensor_logger(path, msl)
            track = ct.load("SL", path, 49.6)
            self.assertAlmostEqual(ct.around(track.gps, START + 660), 2800, delta=1)
            self.assertEqual(bool(track.notes), not msl)
        self.assertIn("25% of fixes too inaccurate", self.report(track))

    def test_cold_air_scale(self):
        path = self.dir / "cold.zip"
        sensor_logger(path, True, scale=1.045)
        self.assertIn("scale 1.045", self.report(ct.load("SL", path, 49.6)))

    def test_barometer_restart(self):
        path = self.dir / "restart.zip"
        sensor_logger(path, True, restart=650)
        self.assertIn("restarted from zero at 10:10:50", self.report(ct.load("SL", path, 49.6)))

    def test_pairs(self):
        text = self.report(ct.read_backup("A", backup(5)), ct.read_backup("B", backup()))
        self.assertIn("A / B: altitude median +5.0 m, spread 0.0 m, drift +0.0 m/h", text)


if __name__ == "__main__":
    unittest.main()
