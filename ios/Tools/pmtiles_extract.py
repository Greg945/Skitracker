#!/usr/bin/env python3
"""Schneidet einen Bereich aus einem (entfernten) PMTiles-v3-Archiv aus, nur mit HTTP-Range-Abrufen.

Reines Python ohne Zusatzpakete, damit kein fremdes Programm installiert werden muss.
Spezifikation: https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md

Aufruf:
  python3 Tools/pmtiles_extract.py URL AUSGABE.pmtiles --bbox 10.17,46.92,10.37,47.03 --maxzoom 15
"""
import argparse
import gzip
import io
import json
import math
import struct
import sys
import urllib.request

HEADER_LEN = 127


# --- Grundlagen ---------------------------------------------------------------

def fetch(url, offset, length, _cache={}):
    if length == 0:
        return b""
    req = urllib.request.Request(url, headers={"Range": f"bytes={offset}-{offset + length - 1}",
                                               "User-Agent": "pmtiles-extract/1"})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
    if len(data) != length:
        raise IOError(f"Range-Abruf lieferte {len(data)} statt {length} Bytes")
    return data


def read_varint(buf, pos):
    result = shift = 0
    while True:
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if b < 0x80:
            return result, pos
        shift += 7


def write_varint(out, n):
    while n >= 0x80:
        out.append((n & 0x7F) | 0x80)
        n >>= 7
    out.append(n)


def decompress(data, compression):
    if compression in (0, 1):   # unbekannt / keine
        return data
    if compression == 2:        # gzip
        return gzip.decompress(data)
    raise ValueError(f"Kompression {compression} nicht unterstützt")


def parse_header(b):
    if b[:7] != b"PMTiles" or b[7] != 3:
        raise ValueError("Kein PMTiles-v3-Archiv")
    vals = struct.unpack_from("<11Q", b, 8)
    keys = ["root_offset", "root_length", "metadata_offset", "metadata_length", "leaf_offset",
            "leaf_length", "data_offset", "data_length", "addressed_tiles", "tile_entries", "tile_contents"]
    h = dict(zip(keys, vals))
    (h["clustered"], h["internal_compression"], h["tile_compression"], h["tile_type"],
     h["min_zoom"], h["max_zoom"]) = struct.unpack_from("<6B", b, 96)
    (h["min_lon"], h["min_lat"], h["max_lon"], h["max_lat"]) = struct.unpack_from("<4i", b, 102)
    h["center_zoom"] = b[118]
    h["center_lon"], h["center_lat"] = struct.unpack_from("<2i", b, 119)
    return h


def serialize_header(h):
    b = bytearray(b"PMTiles\x03")
    b += struct.pack("<11Q", h["root_offset"], h["root_length"], h["metadata_offset"], h["metadata_length"],
                     h["leaf_offset"], h["leaf_length"], h["data_offset"], h["data_length"],
                     h["addressed_tiles"], h["tile_entries"], h["tile_contents"])
    b += struct.pack("<6B", h["clustered"], h["internal_compression"], h["tile_compression"],
                     h["tile_type"], h["min_zoom"], h["max_zoom"])
    b += struct.pack("<4i", h["min_lon"], h["min_lat"], h["max_lon"], h["max_lat"])
    b += struct.pack("<B2i", h["center_zoom"], h["center_lon"], h["center_lat"])
    assert len(b) == HEADER_LEN
    return bytes(b)


def parse_directory(buf):
    n, pos = read_varint(buf, 0)
    entries = [[0, 0, 0, 0] for _ in range(n)]   # tile_id, offset, length, run_length
    last = 0
    for e in entries:
        d, pos = read_varint(buf, pos)
        last += d
        e[0] = last
    for e in entries:
        e[3], pos = read_varint(buf, pos)
    for e in entries:
        e[2], pos = read_varint(buf, pos)
    for i, e in enumerate(entries):
        v, pos = read_varint(buf, pos)
        e[1] = entries[i - 1][1] + entries[i - 1][2] if (v == 0 and i > 0) else v - 1
    return entries


def serialize_directory(entries):
    out = bytearray()
    write_varint(out, len(entries))
    last = 0
    for e in entries:
        write_varint(out, e[0] - last)
        last = e[0]
    for e in entries:
        write_varint(out, e[3])
    for e in entries:
        write_varint(out, e[2])
    for i, e in enumerate(entries):
        if i > 0 and e[1] == entries[i - 1][1] + entries[i - 1][2]:
            write_varint(out, 0)
        else:
            write_varint(out, e[1] + 1)
    return gzip.compress(bytes(out), mtime=0)


# --- Kachel-IDs (Hilbert-Kurve) --------------------------------------------------

def zxy_to_id(z, x, y):
    acc = ((1 << (2 * z)) - 1) // 3
    n = 1 << z
    d = 0
    s = n >> 1
    while s > 0:
        rx = 1 if (x & s) else 0
        ry = 1 if (y & s) else 0
        d += s * s * ((3 * rx) ^ ry)
        if ry == 0:
            if rx == 1:
                x = s - 1 - x
                y = s - 1 - y
            x, y = y, x
        s >>= 1
    return acc + d


def lonlat_to_tile(lon, lat, z):
    n = 1 << z
    x = int((lon + 180.0) / 360.0 * n)
    lat_r = math.radians(lat)
    y = int((1.0 - math.asinh(math.tan(lat_r)) / math.pi) / 2.0 * n)
    return min(max(x, 0), n - 1), min(max(y, 0), n - 1)


# --- Ausschneiden ---------------------------------------------------------------

def find_tile(url, h, tile_id, dir_cache):
    offset, length = h["root_offset"], h["root_length"]
    for _ in range(4):   # maximal 3 Ebenen Unterverzeichnisse
        key = (offset, length)
        if key not in dir_cache:
            dir_cache[key] = parse_directory(decompress(fetch(url, offset, length), h["internal_compression"]))
        entries = dir_cache[key]
        lo, hi = 0, len(entries) - 1
        found = None
        while lo <= hi:
            mid = (lo + hi) // 2
            if entries[mid][0] <= tile_id:
                found = entries[mid]
                lo = mid + 1
            else:
                hi = mid - 1
        if found is None:
            return None
        tid, off, ln, run = found
        if run == 0:   # Verweis auf Unterverzeichnis
            offset, length = h["leaf_offset"] + off, ln
            continue
        return (off, ln) if tile_id < tid + run else None
    return None


def extract(url, out_path, bbox, minzoom, maxzoom):
    head = fetch(url, 0, 16384)
    h = parse_header(head)
    meta_raw = decompress(fetch(url, h["metadata_offset"], h["metadata_length"]), h["internal_compression"])
    maxzoom = min(maxzoom, h["max_zoom"])
    min_lon, min_lat, max_lon, max_lat = bbox

    wanted = []
    for z in range(minzoom, maxzoom + 1):
        x0, y0 = lonlat_to_tile(min_lon, max_lat, z)
        x1, y1 = lonlat_to_tile(max_lon, min_lat, z)
        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                wanted.append(zxy_to_id(z, x, y))
    wanted.sort()
    print(f"{len(wanted)} Kacheln in Zoom {minzoom}–{maxzoom} gesucht", file=sys.stderr)

    dir_cache = {}
    located = []
    for tid in wanted:
        loc = find_tile(url, h, tid, dir_cache)
        if loc:
            located.append((tid, loc[0], loc[1]))

    # Benachbarte Kacheldaten in wenigen großen Abrufen holen.
    by_offset = sorted({(o, l) for _, o, l in located})
    blobs = {}
    i = 0
    while i < len(by_offset):
        start = by_offset[i][0]
        end = start + by_offset[i][1]
        j = i + 1
        while j < len(by_offset) and by_offset[j][0] - end < 256 * 1024 and by_offset[j][0] + by_offset[j][1] - start < 32 * 1024 * 1024:
            end = max(end, by_offset[j][0] + by_offset[j][1])
            j += 1
        chunk = fetch(url, h["data_offset"] + start, end - start)
        for o, l in by_offset[i:j]:
            blobs[(o, l)] = chunk[o - start:o - start + l]
        i = j

    # Neues Archiv: gleiche Inhalte nur einmal speichern, Einträge mit Laufweite zusammenfassen.
    data = bytearray()
    new_off = {}
    entries = []
    for tid, o, l in located:
        if (o, l) not in new_off:
            new_off[(o, l)] = (len(data), l)
            data += blobs[(o, l)]
        off, ln = new_off[(o, l)]
        if entries and entries[-1][1] == off and entries[-1][0] + entries[-1][3] == tid:
            entries[-1][3] += 1
        else:
            entries.append([tid, off, ln, 1])

    root = serialize_directory(entries)
    leaves = b""
    if len(root) > 16384 - HEADER_LEN:
        # Zu groß für den Kopfbereich: in Unterverzeichnisse aufteilen.
        size = 4096
        leaf_entries, blobs_l = [], bytearray()
        for k in range(0, len(entries), size):
            part = serialize_directory(entries[k:k + size])
            leaf_entries.append([entries[k][0], len(blobs_l), len(part), 0])
            blobs_l += part
        root = serialize_directory(leaf_entries)
        leaves = bytes(blobs_l)

    meta = gzip.compress(meta_raw, mtime=0)
    nh = dict(h)
    nh["root_offset"] = HEADER_LEN
    nh["root_length"] = len(root)
    nh["metadata_offset"] = HEADER_LEN + len(root)
    nh["metadata_length"] = len(meta)
    nh["leaf_offset"] = nh["metadata_offset"] + len(meta)
    nh["leaf_length"] = len(leaves)
    nh["data_offset"] = nh["leaf_offset"] + len(leaves)
    nh["data_length"] = len(data)
    nh["addressed_tiles"] = len(located)
    nh["tile_entries"] = len(entries)
    nh["tile_contents"] = len(new_off)
    nh["clustered"] = 1
    nh["internal_compression"] = 2
    nh["min_zoom"], nh["max_zoom"] = minzoom, maxzoom
    nh["min_lon"], nh["min_lat"] = int(min_lon * 1e7), int(min_lat * 1e7)
    nh["max_lon"], nh["max_lat"] = int(max_lon * 1e7), int(max_lat * 1e7)
    nh["center_lon"], nh["center_lat"] = int((min_lon + max_lon) / 2 * 1e7), int((min_lat + max_lat) / 2 * 1e7)
    nh["center_zoom"] = min(maxzoom, 12)
    with open(out_path, "wb") as f:
        f.write(serialize_header(nh) + root + meta + leaves + bytes(data))
    print(f"{out_path}: {len(located)} Kacheln, {len(new_off)} verschiedene, "
          f"{(HEADER_LEN + len(root) + len(meta) + len(leaves) + len(data)) / 1e6:.1f} MB", file=sys.stderr)
    return json.loads(meta_raw or b"{}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("url")
    ap.add_argument("out")
    ap.add_argument("--bbox", required=True, help="minLon,minLat,maxLon,maxLat")
    ap.add_argument("--minzoom", type=int, default=0)
    ap.add_argument("--maxzoom", type=int, default=15)
    args = ap.parse_args()
    bbox = [float(v) for v in args.bbox.split(",")]
    meta = extract(args.url, args.out, bbox, args.minzoom, args.maxzoom)
    print(json.dumps({k: v for k, v in meta.items() if k != "vector_layers"}, ensure_ascii=False)[:600])


if __name__ == "__main__":
    main()
