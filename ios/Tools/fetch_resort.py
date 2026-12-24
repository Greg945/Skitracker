#!/usr/bin/env python3
"""Baut das Offline-Skigebietspaket für die App (PLAN 4.1/4.2).

Quellen:
  Pisten, Lifte:  OpenSkiMap-GeoJSON (OSM-Daten, ODbL) – https://openskimap.org
  Basiskarte:     Protomaps-Basemap-Build (OSM-Daten, ODbL) – https://protomaps.com
  Gelände:        Mapterhorn (Copernicus GLO-30 u. a.) – https://mapterhorn.com
  Schriften:      protomaps/basemaps-assets (Noto Sans, OFL)

Ausgabe (flach, weil Xcode Ressourcen-Unterordner flach ins App-Paket kopiert):
  Skitracker/Resources/Resorts/<id>/
    <id>.resort.json        Manifest: Name, Umgrenzung, Quellen, Lizenz, Prüfbericht
    <id>.runs.geojson       Pisten (Linien und Flächen), vereinfachte Geometrie mit Höhe
    <id>.lifts.geojson      Lifte mit Typ, Dauer, Kapazität …
    <id>.basemap.pmtiles    Vektorkacheln Zoom 0–15
    <id>.terrain.pmtiles    Höhenkacheln (Terrarium/WebP) Zoom 0–12
  Skitracker/Resources/Map/
    glyph~<Schrift ohne Leerzeichen>~<Bereich>.pbf

Korrekturen ohne Code: Tools/resorts/<id>.overrides.json  { "<pisten- oder lift-id>": {"ref": "12", ...} }

Aufruf:
  python3 Tools/fetch_resort.py ischgl
  python3 Tools/fetch_resort.py ischgl --skip-tiles     (nur Pisten/Lifte neu)
"""
import argparse
import datetime
import json
import math
import os
import sys
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
import pmtiles_extract  # noqa: E402

RESORTS = {
    "ischgl": {
        "name": "Silvretta Arena Ischgl/Samnaun",
        "openskimap_id": "7c2f2690d339d9df6f820e7c6e596a9b0ba3dce5",
        "center": [10.29, 46.98],
        "zoom": 12.5,
        # Teilgebiete für Abzeichen (Pisten-Sammlung): erkannt am Buchstaben der Liftnummer.
        "regions": [{"id": "samnaun", "name": "Samnaun", "liftRefPrefixes": ["L", "M", "N", "O", "P"]}],
        # Quellen (24.12.2026): ischgl.gv.at/Notrufnummern, Liftinfos Samnaun 2025/26. Vor jedem Winter prüfen.
        "emergency": [{"title": "Pistenrettung Ischgl", "number": "+43 5444 606 600"},
                      {"title": "Pistenrettung Samnaun", "number": "+41 81 861 86 51", "region": "samnaun"}],
    },
}

OSM_BASE = "https://tiles.openskimap.org/geojson/"
BASEMAP_URL = "https://build.protomaps.com/{date}.pmtiles"
TERRAIN_URL = "https://download.mapterhorn.com/planet.pmtiles"
GLYPH_URL = "https://raw.githubusercontent.com/protomaps/basemaps-assets/main/fonts/{font}/{range}.pbf"
FONTS = ["Noto Sans Regular", "Noto Sans Medium", "Noto Sans Italic"]
GLYPH_RANGES = ["0-255", "256-511", "8192-8447"]
CACHE = "build/osm"
EARTH_R = 6_371_000.0
RUN_USES = {"downhill", "connection"}


def download(url, path):
    if os.path.exists(path):
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    print("Lade", url, file=sys.stderr)
    req = urllib.request.Request(url, headers={"User-Agent": "skitracker-fetch/1", "Accept-Encoding": "identity"})
    with urllib.request.urlopen(req, timeout=600) as r, open(path + ".part", "wb") as f:
        while chunk := r.read(1 << 20):
            f.write(chunk)
    os.rename(path + ".part", path)


def features_of(path, area_id):
    """OpenSkiMap-Dateien haben ein Feature pro Zeile: schnell filtern ohne alles zu laden."""
    with open(path, encoding="utf-8") as f:
        for line in f:
            if area_id in line:
                line = line.strip().rstrip(",")
                if line.startswith("{\"type\":\"Feature\""):
                    yield json.loads(line)


# --- Geometrie ------------------------------------------------------------------

def local(p, origin):
    n = math.radians(p[1] - origin[1]) * EARTH_R
    e = math.radians(p[0] - origin[0]) * EARTH_R * math.cos(math.radians(origin[1]))
    return e, n


def seg_dist(p, a, b):
    ax, ay = a
    bx, by = b
    px, py = p
    dx, dy = bx - ax, by - ay
    if dx == 0 and dy == 0:
        return math.hypot(px - ax, py - ay)
    t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - ax - t * dx, py - ay - t * dy)


def simplify(coords, tol=2.0):
    """Douglas-Peucker in Metern, behält Höhe."""
    if len(coords) < 3:
        return coords
    origin = coords[0]
    pts = [local(c, origin) for c in coords]
    keep = [False] * len(coords)
    keep[0] = keep[-1] = True
    stack = [(0, len(coords) - 1)]
    while stack:
        i, j = stack.pop()
        best, idx = 0, None
        for k in range(i + 1, j):
            d = seg_dist(pts[k], pts[i], pts[j])
            if d > best:
                best, idx = d, k
        if idx is not None and best > tol:
            keep[idx] = True
            stack += [(i, idx), (idx, j)]
    return [c for c, k in zip(coords, keep) if k]


def round_coords(coords):
    return [[round(c[0], 6), round(c[1], 6)] + ([round(c[2], 1)] if len(c) > 2 and c[2] is not None else [])
            for c in coords]


def length_m(coords):
    total = 0.0
    for a, b in zip(coords, coords[1:]):
        e, n = local(b, a)
        total += math.hypot(e, n)
    return total


def elevations(coords):
    zs = [c[2] for c in coords if len(c) > 2 and c[2] is not None]
    return (min(zs), max(zs)) if zs else (None, None)


# --- Pisten und Lifte -------------------------------------------------------------

def build_runs(area_id, overrides):
    out = []
    for f in features_of(f"{CACHE}/runs.geojson", area_id):
        p, g = f["properties"], f["geometry"]
        uses = set(p.get("uses") or [])
        if not uses & RUN_USES or p.get("status") not in (None, "operating"):
            continue
        if g["type"] == "LineString":
            coords = round_coords(simplify(g["coordinates"]))
            geometry = {"type": "LineString", "coordinates": coords}
            line = coords
        elif g["type"] == "Polygon":
            rings = [round_coords(simplify(r, 3.0)) for r in g["coordinates"]]
            geometry = {"type": "Polygon", "coordinates": rings}
            line = rings[0]
        else:
            continue
        lo, hi = elevations(line)
        props = {
            "id": p["id"],
            "ref": p.get("ref"),
            "name": p.get("name"),
            "difficulty": p.get("difficulty") or "unknown",
            "area": g["type"] == "Polygon",
            "connection": uses == {"connection"},
            "oneway": p.get("oneway"),
            "length": round(length_m(line)) if g["type"] == "LineString" else None,
            "minEle": lo, "maxEle": hi,
            "osm": (p.get("sources") or [{}])[0].get("id"),
        }
        props.update(overrides.get(p["id"], {}))
        out.append({"type": "Feature", "geometry": geometry, "properties": props})
    out.sort(key=lambda f: f["properties"]["id"])
    return out


def build_lifts(area_id, overrides):
    out = []
    for f in features_of(f"{CACHE}/lifts.geojson", area_id):
        p, g = f["properties"], f["geometry"]
        if g["type"] != "LineString" or p.get("status") not in (None, "operating"):
            continue
        coords = round_coords(simplify(g["coordinates"], 3.0))
        lo, hi = elevations(coords)
        props = {
            "id": p["id"],
            "ref": p.get("ref"),
            "name": p.get("name"),
            "liftType": p.get("liftType") or "unknown",
            "capacity": p.get("capacity"),
            "duration": p.get("duration"),
            "bubble": p.get("bubble"),
            "heating": p.get("heating"),
            "length": round(length_m(coords)),
            "bottomEle": coords[0][2] if len(coords[0]) > 2 else lo,
            "topEle": coords[-1][2] if len(coords[-1]) > 2 else hi,
            "osm": (p.get("sources") or [{}])[0].get("id"),
        }
        props.update(overrides.get(p["id"], {}))
        out.append({"type": "Feature", "geometry": {"type": "LineString", "coordinates": coords},
                    "properties": props})
    out.sort(key=lambda f: f["properties"]["id"])
    return out


def bbox_of(features, margin_m=1000):
    xs, ys = [], []
    for f in features:
        g = f["geometry"]
        rings = [g["coordinates"]] if g["type"] == "LineString" else g["coordinates"]
        for r in rings:
            for c in r:
                xs.append(c[0])
                ys.append(c[1])
    lat = (min(ys) + max(ys)) / 2
    dlat = math.degrees(margin_m / EARTH_R)
    dlon = math.degrees(margin_m / (EARTH_R * math.cos(math.radians(lat))))
    return [round(min(xs) - dlon, 4), round(min(ys) - dlat, 4), round(max(xs) + dlon, 4), round(max(ys) + dlat, 4)]


def quality_report(runs, lifts):
    lines = [f for f in runs if not f["properties"]["area"] and not f["properties"]["connection"]]
    return {
        "runs": len(runs),
        "runLines": len(lines),
        "runLinesWithRef": sum(1 for f in lines if f["properties"]["ref"]),
        "runLinesWithName": sum(1 for f in lines if f["properties"]["name"]),
        "runLinesWithoutDifficulty": sum(1 for f in lines if f["properties"]["difficulty"] == "unknown"),
        "lifts": len(lifts),
        "liftsWithName": sum(1 for f in lifts if f["properties"]["name"]),
        "liftsWithoutType": sum(1 for f in lifts if f["properties"]["liftType"] == "unknown"),
    }


def write_json(path, obj):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, separators=(",", ":"))
    print(f"{path}: {os.path.getsize(path) / 1e3:.0f} kB", file=sys.stderr)


def latest_basemap_url():
    day = datetime.date.today()
    for _ in range(10):
        url = BASEMAP_URL.format(date=day.strftime("%Y%m%d"))
        try:
            pmtiles_extract.fetch(url, 0, 7)
            return url
        except Exception:
            day -= datetime.timedelta(days=1)
    raise RuntimeError("Kein Protomaps-Build der letzten 10 Tage gefunden")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("resort", choices=sorted(RESORTS))
    ap.add_argument("--skip-tiles", action="store_true")
    ap.add_argument("--refresh", action="store_true", help="OpenSkiMap-Dateien neu laden")
    args = ap.parse_args()
    cfg = RESORTS[args.resort]
    rid = args.resort
    out_dir = f"Skitracker/Resources/Resorts/{rid}"
    os.makedirs(out_dir, exist_ok=True)

    for name in ("runs", "lifts"):
        path = f"{CACHE}/{name}.geojson"
        if args.refresh and os.path.exists(path):
            os.remove(path)
        download(OSM_BASE + name + ".geojson", path)

    ov_path = f"Tools/resorts/{rid}.overrides.json"
    overrides = json.load(open(ov_path, encoding="utf-8")) if os.path.exists(ov_path) else {}
    runs = build_runs(cfg["openskimap_id"], overrides)
    lifts = build_lifts(cfg["openskimap_id"], overrides)
    bbox = bbox_of(runs + lifts)
    write_json(f"{out_dir}/{rid}.runs.geojson", {"type": "FeatureCollection", "features": runs})
    write_json(f"{out_dir}/{rid}.lifts.geojson", {"type": "FeatureCollection", "features": lifts})

    basemap_url = None
    if not args.skip_tiles:
        basemap_url = latest_basemap_url()
        pmtiles_extract.extract(basemap_url, f"{out_dir}/{rid}.basemap.pmtiles", bbox, 0, 15)
        pmtiles_extract.extract(TERRAIN_URL, f"{out_dir}/{rid}.terrain.pmtiles", bbox, 0, 12)
        map_dir = "Skitracker/Resources/Map"
        os.makedirs(map_dir, exist_ok=True)
        for font in FONTS:
            for rng in GLYPH_RANGES:
                url = GLYPH_URL.format(font=urllib.parse.quote(font), range=rng)
                # Ohne Leerzeichen, damit der Schriftname in der Glyphen-URL nicht kodiert werden muss.
                download(url, f"{map_dir}/glyph~{font.replace(' ', '')}~{rng}.pbf")

    manifest = {
        "id": rid,
        "name": cfg["name"],
        "center": cfg["center"],
        "zoom": cfg["zoom"],
        "bbox": bbox,
        "regions": cfg.get("regions", []),
        "emergency": cfg.get("emergency", []),
        "generated": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "sources": {
            "runsLifts": "OpenSkiMap (" + OSM_BASE + ")",
            "basemap": basemap_url or "unverändert",
            "terrain": TERRAIN_URL,
        },
        "attribution": "Kartendaten © OpenStreetMap-Mitwirkende (ODbL), aufbereitet von OpenSkiMap und "
                       "Protomaps; Gelände © Mapterhorn (Copernicus DEM)",
        "quality": quality_report(runs, lifts),
    }
    write_json(f"{out_dir}/{rid}.resort.json", manifest)
    print(json.dumps(manifest["quality"], indent=1))


if __name__ == "__main__":
    main()
