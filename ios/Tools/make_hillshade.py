#!/usr/bin/env python3
"""Zeichnet die graue Bergkarte eines Skigebiets als ein einziges Bild mit weichem Rand.

Vorher rechnete MapLibre die Schattierung aus `<id>.terrain.pmtiles`. Dessen Kacheln reichen je Zoomstufe
verschieden weit: Die graue Fläche war ein Quadrat mit harter Kante, das beim Zoomen die Größe wechselte und
Kachel für Kachel nachlud. Ein Bild ist ganz da oder gar nicht, und außerhalb des Skigebiets ist es durchsichtig.

Braucht Pillow und NumPy. Aufruf aus `ios/`:
  python3 Tools/make_hillshade.py Skitracker/Resources/Resorts/ischgl
Schreibt `<id>.hillshade.webp` und gibt die Ecken aus (stehen auch in `<id>.hillshade.json`).
"""
import gzip
import io
import json
import math
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image

FULL_M = 500       # so weit neben Pisten und Liften ist die Schattierung voll da
FADE_M = 1300      # danach läuft sie über diese Strecke aus
EDGE_M = 900       # am Rand der Höhendaten muss sie weg sein
OPACITY = 0.92


def varint(b, p):
    r = s = 0
    while True:
        x = b[p]
        p += 1
        r |= (x & 127) << s
        s += 7
        if x < 128:
            return r, p


def tile_zxy(t):
    z = 0
    while t >= 4 ** z:
        t -= 4 ** z
        z += 1
    x = y = 0
    s = 1
    while s < 2 ** z:
        rx = 1 & (t // 2)
        ry = 1 & (t ^ rx)
        if ry == 0:
            if rx == 1:
                x, y = s - 1 - x, s - 1 - y
            x, y = y, x
        x += s * rx
        y += s * ry
        t //= 4
        s *= 2
    return z, x, y


def read_tiles(path):
    """{(z, x, y): Bytes}; nur Wurzelverzeichnis, mehr braucht ein Skigebiet nicht."""
    b = path.read_bytes()
    root, root_len = struct.unpack("<QQ", b[8:24])
    data = struct.unpack("<Q", b[56:64])[0]
    d = b[root:root + root_len]
    if b[97] == 2:
        d = gzip.decompress(d)
    n, p = varint(d, 0)
    columns = []
    for _ in range(4):
        col = []
        for _ in range(n):
            v, p = varint(d, p)
            col.append(v)
        columns.append(col)
    out, tile, end = {}, 0, 0
    for delta, run, length, off in zip(*columns):
        if run == 0:
            raise SystemExit("Blattverzeichnisse nicht unterstützt")
        tile += delta
        start = end if off == 0 else off - 1
        end = start + length
        for i in range(run):
            out[tile_zxy(tile + i)] = b[data + start:data + end]
    return out


def hull_distance(points, gx, gy):
    """Abstand zur konvexen Hülle der Punkte (innen 0), in Pixeln. Ohne Hülle hätte das Bild Buchten und Löcher."""
    def half(ps):
        out = []
        for p in ps:
            while len(out) > 1 and (out[-1][0] - out[-2][0]) * (p[1] - out[-2][1]) - (out[-1][1] - out[-2][1]) * (p[0] - out[-2][0]) <= 0:
                out.pop()
            out.append(p)
        return out[:-1]
    hull = half(points) + half(points[::-1])
    best, inside = np.full(gx.shape, np.inf), np.ones(gx.shape, bool)
    for (ax, ay), (bx, by) in zip(hull, hull[1:] + hull[:1]):
        dx, dy = bx - ax, by - ay
        t = np.clip(((gx - ax) * dx + (gy - ay) * dy) / (dx * dx + dy * dy), 0, 1)
        best = np.minimum(best, np.hypot(gx - ax - t * dx, gy - ay - t * dy))
        inside &= dx * (gy - ay) - dy * (gx - ax) >= 0
    return np.where(inside, 0, best)


def main(folder):
    folder = Path(folder)
    rid = folder.name
    tiles = read_tiles(folder / f"{rid}.terrain.pmtiles")
    z = max(k[0] for k in tiles)
    xs = sorted({k[1] for k in tiles if k[0] == z})
    ys = sorted({k[2] for k in tiles if k[0] == z})
    size = Image.open(io.BytesIO(tiles[(z, xs[0], ys[0])])).width
    h = np.zeros((len(ys) * size, len(xs) * size))
    for j, y in enumerate(ys):
        for i, x in enumerate(xs):
            rgb = np.asarray(Image.open(io.BytesIO(tiles[(z, x, y)])).convert("RGB"), dtype=float)
            h[j * size:(j + 1) * size, i * size:(i + 1) * size] = rgb[..., 0] * 256 + rgb[..., 1] + rgb[..., 2] / 256 - 32768

    n = 2 ** z
    lat = lambda y: math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * y / n))))
    west, east = xs[0] / n * 360 - 180, (xs[-1] + 1) / n * 360 - 180
    north, south = lat(ys[0]), lat(ys[-1] + 1)
    meters = 40075016.686 * math.cos(math.radians((north + south) / 2)) / n / size   # je Pixel

    # Licht von Nordwesten, dazu schwächer von beiden Seiten: Sonst verschwinden Grate in Lichtrichtung.
    gy, gx = np.gradient(h, meters)
    norm = np.sqrt(gx ** 2 + gy ** 2 + 1)
    shade = np.zeros_like(h)
    flat = 0.0
    for azimuth, weight in ((315, 0.6), (270, 0.2), (0, 0.2)):
        a, alt = math.radians(azimuth), math.radians(45)
        lx, ly, lz = math.sin(a) * math.cos(alt), -math.cos(a) * math.cos(alt), math.sin(alt)
        shade += weight * (-gx * lx - gy * ly + lz) / norm
        flat += weight * lz
    # Eben = helles Grau, Schatten und Licht wie vorher (#5b6573 bis Weiß).
    t = np.clip((shade - flat) / 0.62, -1, 0.5)
    dark, mid, light = (np.array(c, dtype=float) for c in ((91, 101, 115), (226, 230, 236), (255, 255, 255)))
    low = np.clip(-t, 0, 1)[..., None] ** 0.85
    high = np.clip(t * 2, 0, 1)[..., None]
    rgb = mid + (dark - mid) * low + (light - mid) * high

    # Abstand zur Hülle um alle Pisten und Lifte, auf einem groben Raster gerechnet.
    step = 8
    points = []
    for name in ("runs", "lifts"):
        for f in json.loads((folder / f"{rid}.{name}.geojson").read_text(encoding="utf-8"))["features"]:
            def walk(c):
                if isinstance(c[0], (int, float)):
                    points.append(c[:2])
                else:
                    for child in c:
                        walk(child)
            walk(f["geometry"]["coordinates"])
    p = np.array(points)
    px = (p[:, 0] - west) / (east - west) * h.shape[1]
    merc = np.arcsinh(np.tan(np.radians(p[:, 1])))
    py = ((1 - merc / math.pi) / 2 * n - ys[0]) * size
    gyy, gxx = np.mgrid[step / 2:h.shape[0]:step, step / 2:h.shape[1]:step]
    dist = hull_distance(sorted(set(zip(px.tolist(), py.tolist()))), gxx, gyy) * meters
    edge = np.minimum.reduce([gxx, gyy, h.shape[1] - gxx, h.shape[0] - gyy]) * meters
    smooth = lambda v: (lambda c: c * c * (3 - 2 * c))(np.clip(v, 0, 1))
    mask = smooth((FULL_M + FADE_M - dist) / FADE_M) * smooth((edge - 100) / EDGE_M)
    alpha = np.asarray(Image.fromarray((mask * 255).astype(np.uint8)).resize((h.shape[1], h.shape[0]), Image.BICUBIC), dtype=float) * OPACITY
    alpha[0, :] = alpha[-1, :] = 0
    alpha[:, 0] = alpha[:, -1] = 0

    out = np.dstack([rgb, alpha]).round().clip(0, 255).astype(np.uint8)
    image = folder / f"{rid}.hillshade.webp"
    Image.fromarray(out).save(image, quality=82, alpha_quality=90, method=6)
    corners = [[west, north], [east, north], [east, south], [west, south]]
    corners = [[round(a, 7), round(b, 7)] for a, b in corners]
    (folder / f"{rid}.hillshade.json").write_text(json.dumps({"coordinates": corners}) + "\n", encoding="utf-8", newline="\n")
    print(image, out.shape, image.stat().st_size // 1024, "KB", corners, f"{meters:.1f} m/px", "Rand min. Abstand:", round(edge[dist == 0].min()))


if __name__ == "__main__":
    main(sys.argv[1])
