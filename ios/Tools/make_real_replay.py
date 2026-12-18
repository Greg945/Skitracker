#!/usr/bin/env python3
"""Erzeugt einen synthetischen Skitag auf den ECHTEN Pisten und Liften von Ischgl.

Grundlage ist das Skigebiets-Paket (Tools/fetch_resort.py). Abfahrten werden als kürzeste
Wege bergab durch das Pistennetz geplant (Dijkstra), Lifte entlang ihrer Seillinie gefahren.
Die Soll-Abschnitte („truth“) enthalten zusätzlich die Pisten- bzw. Lift-Gruppen
(`keys`, wie `Piste.groupKey`/`Lift.groupKey` in der App) für den Test der Pisten-Zuordnung.

Aufruf:
  python3 Tools/make_real_replay.py
"""
import heapq
import json
import math
import os
import sys
from datetime import datetime, timezone

sys.path.insert(0, os.path.dirname(__file__))
from make_replay import Day, local_vec, offset, EARTH_R  # noqa: E402

PKG = "Skitracker/Resources/Resorts/ischgl"
OUT = "Skitracker/Resources/Replays/ischgl_real_day.skireplay"


def piste_key(p):
    for k in ("ref", "name"):
        if p.get(k):
            return f"piste:{p[k]}"
    return f"piste:{p['id']}"


def lift_key(p):
    return f"lift:{p['ref'] or p['id']}"


def dist(a, b):
    n, e = local_vec(a, b)
    return math.hypot(n, e)


def densify(coords, step=15.0):
    out = [coords[0]]
    for a, b in zip(coords, coords[1:]):
        d = dist(a, b)
        n = max(1, int(d // step))
        for k in range(1, n + 1):
            f = k / n
            out.append((a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f))
    return out


class Network:
    """Pistennetz als Graph: Knoten = verdichtete Punkte, Kanten bergab entlang der Piste
    plus kurze Übergänge zwischen nahen Pisten."""

    def __init__(self, runs):
        self.nodes = []      # (lat, lon, ele, key)
        self.edges = {}      # node -> [(node, cost)]
        grid = {}
        for f in runs:
            p = f["properties"]
            if p["area"] or f["geometry"]["type"] != "LineString":
                continue
            coords = [(c[1], c[0], c[2]) for c in f["geometry"]["coordinates"] if len(c) > 2]
            if len(coords) < 2:
                continue
            if coords[0][2] < coords[-1][2]:
                coords.reverse()   # immer bergab
            key = piste_key(p) if not p["connection"] else "piste:Skiweg"
            prev = None
            for c in densify(coords):
                idx = len(self.nodes)
                self.nodes.append((c[0], c[1], c[2], key))
                self.edges[idx] = []
                if prev is not None:
                    self.edges[prev].append((idx, dist(self.nodes[prev], c)))
                prev = idx
                grid.setdefault(self.cell(c), []).append(idx)
        # Übergänge zwischen Pisten (≤ 25 m, nicht nennenswert bergauf)
        for idx, n in enumerate(self.nodes):
            cx, cy = self.cell(n)
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    for j in grid.get((cx + dx, cy + dy), []):
                        if j != idx and self.nodes[j][3] != n[3]:
                            d = dist(n, self.nodes[j])
                            if d <= 25 and self.nodes[j][2] <= n[2] + 3:
                                self.edges[idx].append((j, d + 30))
        self.grid = grid

    @staticmethod
    def cell(c):
        return (int(c[1] * 1000), int(c[0] * 1000))   # ~75 × 110 m

    def near(self, p, radius):
        cx, cy = self.cell(p)
        out = []
        for dx in range(-2, 3):
            for dy in range(-2, 3):
                for j in self.grid.get((cx + dx, cy + dy), []):
                    d = dist(p, self.nodes[j])
                    if d <= radius:
                        out.append((j, d))
        return out

    def route(self, start, goal, radius=120):
        starts = self.near(start, radius)
        goals = {j for j, _ in self.near(goal, radius)}
        best = {}
        heap = [(d * 3, j, None) for j, d in starts]
        heapq.heapify(heap)
        prev = {}
        while heap:
            cost, node, parent = heapq.heappop(heap)
            if node in best:
                continue
            best[node] = cost
            prev[node] = parent
            if node in goals:
                path = []
                while node is not None:
                    path.append(node)
                    node = prev[node]
                return [self.nodes[i] for i in reversed(path)]
            for nxt, c in self.edges[node]:
                if nxt not in best:
                    heapq.heappush(heap, (cost + c, nxt, node))
        return None


def main():
    runs = json.load(open(f"{PKG}/ischgl.runs.geojson", encoding="utf-8"))["features"]
    lifts = {f["properties"]["name"]: f for f in json.load(open(f"{PKG}/ischgl.lifts.geojson", encoding="utf-8"))["features"]}
    net = Network(runs)

    def lift_line(name):
        f = lifts[name]
        return [(c[1], c[0], c[2]) for c in f["geometry"]["coordinates"]], lift_key(f["properties"])

    d = Day(23, outliers=3)
    d.base_alt = lift_line("Silvrettabahn I")[0][0][2]

    def ride(names, speed):
        keys = []
        d.truth_keys("lift", [])
        for name in names:
            line, key = lift_line(name)
            if key not in keys:
                keys.append(key)
            walk_to(line[0])
            d.activity("stationary", "medium")
            travel_path(line, lambda f: speed, step=2.0, turns=0)
        d.patch_truth_keys(keys)

    def walk_to(p):
        if dist(d.pos, p) > 15:
            d.travel(d.pos, p, lambda f: 1.3, step=2.0, turns=0)
        d.pos = p

    def ski_to(target_lift, vmax):
        start = d.pos
        goal = lift_line(target_lift)[0][0]
        path = net.route(start, goal)
        if path is None:
            raise SystemExit(f"Kein Weg zur {target_lift}")
        # Pisten mit nennenswertem Anteil (≥ 150 m) als Soll; kürzere Stücke dürfen fehlen oder dazukommen
        keys, lengths = [], {}
        for a, b in zip(path, path[1:]):
            lengths[a[3]] = lengths.get(a[3], 0) + dist(a, b)
        for n in path:
            if lengths.get(n[3], 0) >= 150 and (not keys or keys[-1] != n[3]):
                keys.append(n[3])
        d.truth_keys("run", keys)
        d.activity("unknown", "low")
        total = sum(dist(a, b) for a, b in zip(path, path[1:]))
        phase = (len(keys) * 1.7) % 6.28

        def speed(f):
            ramp = min(1.0, f * total / 60.0, (1.0 - f) * total / 50.0)
            return max(2.0, vmax * ramp * (0.75 + 0.25 * math.sin(f * 30 + phase)))

        travel_path([(n[0], n[1], n[2]) for n in path], speed, step=1.0, turns=6.0)
        walk_to(goal)
        return keys

    def travel_path(path, speed_fn, step, turns):
        cum = [0.0]
        for a, b in zip(path, path[1:]):
            cum.append(cum[-1] + dist(a, b))
        total = cum[-1]
        s, k = 0.0, 0
        while s < total:
            while k + 1 < len(cum) - 1 and cum[k + 1] < s:
                k += 1
            a, b = path[k], path[k + 1]
            seg = max(cum[k + 1] - cum[k], 1e-6)
            f = (s - cum[k]) / seg
            lat = a[0] + (b[0] - a[0]) * f
            lon = a[1] + (b[1] - a[1]) * f
            alt = a[2] + (b[2] - a[2]) * f
            n, e = local_vec(a, b)
            course = (math.degrees(math.atan2(e, n)) + 360) % 360
            lateral = turns * math.sin(s / 35.0) if turns else 0.0
            # Schwünge quer zur Fahrtrichtung
            p = offset((lat, lon, alt), -math.sin(math.radians(course)) * lateral,
                       math.cos(math.radians(course)) * lateral)
            v = speed_fn(s / total)
            d.sample(p, v, course)
            d._track_truth(p, v, step)
            s += v * step
            d.t += step
        d.pos = path[-1]

    # --- Der Tag ---------------------------------------------------------------
    a1 = lift_line("Silvrettabahn I")[0][0]
    d.pos = offset(a1, -60.0, -80.0)
    d.truth("walk")
    d.activity("walking")
    walk_to(a1)
    d.stand(180, "queue")
    ride(["Silvrettabahn I", "Silvrettabahn II"], 6.0)
    d.stand(90, "pause", "walking")
    plan = [("Idjochbahn", "Flimjochbahn", 18), ("Flimjochbahn", "Idjochbahn", 20),
            ("Idjochbahn", "Höllbodenbahn", 19), ("Höllbodenbahn", "Gratbahn", 17)]
    for lift, target, vmax in plan:
        walk_to(lift_line(lift)[0][0])
        d.stand(d.rng.uniform(60, 200), "queue")
        ride([lift], 5.0)
        ski_to(target, vmax)
    walk_to(lift_line("Gratbahn")[0][0])
    d.stand(120, "queue")
    ride(["Gratbahn"], 5.0)
    ski_to("Pardatschgratbahn", 20)      # Talabfahrt nach Ischgl
    d.stand(120, "pause")

    header = {
        "type": "header", "version": 1, "name": "Ischgl – echter Pistenplan (synthetisch)",
        "startDate": datetime(2026, 1, 17, 8, 30, tzinfo=timezone.utc).isoformat().replace("+00:00", "Z"),
        "source": "synthetic", "seed": 23,
        "expected": {
            "distance": round(d.true_distance, 1), "ascent": round(d.true_ascent, 1),
            "descent": round(d.true_descent, 1), "maxSpeed": round(d.true_max_speed, 2),
            "movingTime": round(d.true_moving_time, 1),
            "runs": sum(1 for l in d.lines if '"kind":"run"' in l),
            "lifts": sum(1 for l in d.lines if '"kind":"lift"' in l),
        },
    }
    with open(OUT, "w", encoding="utf-8") as fh:
        fh.write(json.dumps(header, ensure_ascii=False, separators=(",", ":")) + "\n")
        fh.write("\n".join(d.lines) + "\n")
    for l in d.lines:
        if '"truth"' in l:
            print(l)
    print(f"{OUT}: {len(d.lines)} Ereignisse, {d.t / 3600:.1f} h", file=sys.stderr)


if __name__ == "__main__":
    main()
