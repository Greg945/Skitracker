#!/usr/bin/env python3
"""Hütten, WCs und Pistenrettung für die App, aus OpenStreetMap (ODbL) über die Overpass-API.

Ausgabe: Skitracker/Resources/Resorts/<id>/<id>.pois.json (Format in ../docs/formats.md).
Es zählt nur, was man mit Ski erreicht: höchstens MAX_DISTANCE neben einer Piste oder einem Lift und über MIN_ALTITUDE.

Aufruf:  python3 Tools/fetch_pois.py ischgl
"""
import datetime
import json
import math
import pathlib
import sys
import urllib.parse
import urllib.request

MAX_DISTANCE = 60      # m
MIN_ALTITUDE = {'hut': 1840, 'toilet': 1900, 'rescue': 1900}
# Trotz der Höhe dabei (Berggasthäuser im Fimbatal)
ALWAYS = {'Berghotel Bodenalpe', 'Bodenalp-Kiosk'}
ROOT = pathlib.Path(__file__).resolve().parent.parent / 'Skitracker/Resources/Resorts'


def kind(tags):
    if tags.get('emergency') == 'mountain_rescue':
        return 'rescue'
    if tags.get('tourism') in ('alpine_hut', 'wilderness_hut') or tags.get('amenity') in ('restaurant', 'cafe', 'bar', 'fast_food', 'biergarten'):
        return 'hut'
    return 'toilet' if tags.get('amenity') == 'toilets' else None


def main(resort):
    folder = ROOT / resort
    points = []

    def walk(c):
        if isinstance(c[0], (int, float)):
            points.append(c)
        else:
            for x in c:
                walk(x)
    for part in ('runs', 'lifts'):
        for f in json.loads((folder / f'{resort}.{part}.geojson').read_text())['features']:
            walk(f['geometry']['coordinates'])
    west, east = min(p[0] for p in points), max(p[0] for p in points)
    south, north = min(p[1] for p in points), max(p[1] for p in points)
    box = f'({south:.4f},{west:.4f},{north:.4f},{east:.4f})'
    query = ('[out:json][timeout:60];('
             f'nwr["tourism"~"^(alpine_hut|wilderness_hut)$"]{box};'
             f'nwr["amenity"~"^(restaurant|cafe|bar|fast_food|biergarten|toilets)$"]{box};'
             f'nwr["emergency"="mountain_rescue"]{box};);out center tags;')
    request = urllib.request.Request('https://overpass-api.de/api/interpreter?' + urllib.parse.urlencode({'data': query}),
                                     headers={'User-Agent': 'resort-data-script/1.0', 'Accept': 'application/json'})
    elements = json.load(urllib.request.urlopen(request, timeout=90))['elements']
    scale = math.cos(math.radians((south + north) / 2)) * 111_320

    places = []
    for e in elements:
        tags, k = e['tags'], kind(e['tags'])
        name = tags.get('name')
        if k is None or tags.get('access') in ('private', 'no') or (k == 'hut' and not name):
            continue
        lat, lon = (e['lat'], e['lon']) if 'lat' in e else (e['center']['lat'], e['center']['lon'])

        def distance(p):
            return math.hypot((p[0] - lon) * scale, (p[1] - lat) * 111_320)
        near = min(points, key=distance)
        altitude = near[2] if len(near) > 2 else 0
        if distance(near) > MAX_DISTANCE or (altitude < MIN_ALTITUDE[k] and name not in ALWAYS):
            continue
        place = {'id': f"{e['type']}/{e['id']}", 'kind': k, 'lat': round(lat, 5), 'lon': round(lon, 5)}
        if name:
            place['name'] = name
        places.append(place)
    places.sort(key=lambda p: (p['kind'], p.get('name', ''), p['id']))
    out = folder / f'{resort}.pois.json'
    out.write_text(json.dumps({'asOf': datetime.date.today().isoformat(), 'source': 'OpenStreetMap (ODbL)', 'places': places},
                              ensure_ascii=False, indent=1) + '\n')
    print(out.name, {k: sum(p['kind'] == k for p in places) for k in MIN_ALTITUDE})
    print(', '.join(p['name'] for p in places if p['kind'] == 'hut'))


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'ischgl')
