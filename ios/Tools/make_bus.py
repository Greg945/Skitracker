#!/usr/bin/env python3
"""Busplan für die App aus den offiziellen PDF-Fahrplänen (Paznauntaler Verkehrsunternehmen, auf ischgl.com/de/winter/skibus).

Eingabe:  Tools/resorts/<id>.bus-raw.json, die Tabellen der PDFs: je PDF-Seite eine Liste von Tabellen, je Fahrt „Kurs/Hinweis/Zeiten“.
          Zeiten: „(485)“ = erste Abfahrt in Minuten ab Mitternacht, danach je Halt eine Ziffer (Basis 36) = Minuten seit dem letzten Halt, „-“ = hält nicht.
Ausgabe:  Skitracker/Resources/Resorts/<id>/<id>.bus.json (Format in ../docs/formats.md).

Jeden Winter: Tabellen, Hinweise (SERVICES), Ferien und Feiertage neu übernehmen.
Aufruf:  python3 Tools/make_bus.py
"""
import datetime as dt
import json
import pathlib

TOOLS = pathlib.Path(__file__).resolve().parent
OUT = TOOLS.parent / 'Skitracker/Resources/Resorts/ischgl/ischgl.bus.json'
START, END = '2026-11-26', '2027-05-02'

# Halte in Fahrtrichtung Galtür mit Lage (OpenStreetMap, ODbL). Der Halt „Kappl Mittelschule“ (nur an Schultagen) fehlt mit Absicht.
STOPS = {
    'Landeck-Zams Bahnhof': (47.14859, 10.57812), 'Landeck Perjener Brücke': (47.14662, 10.57201), 'Landeck Zentrum': (47.14078, 10.56626),
    'Landeck Uni Campus': (47.14196, 10.56022), 'Landeck Bruggen': (47.14071, 10.55539), 'Landeck Flirstraße': (47.14084, 10.54933),
    'Landeck Stampfle': (47.14112, 10.54485), 'Grins Graf': (47.13916, 10.53339), 'Grins Gurnau': (47.13657, 10.52590),
    'Pians Fa. Handl': (47.13493, 10.51777), 'Pians Dorf': (47.13522, 10.51195), 'Pians Abzw Silvretta': (47.13137, 10.50626),
    'Tobadill Wiesberg': (47.11464, 10.49208), 'Kappl Seeberbrücke': (47.09032, 10.47313), 'See Elis': (47.08654, 10.47012),
    'See Dorf/Bergbahn': (47.08267, 10.46354), 'See Schnatzerau': (47.07964, 10.45824), 'See Habigen': (47.07690, 10.44858),
    'See Sesselebene': (47.07371, 10.43616), 'Kappl Abzw Holdernach': (47.07149, 10.41822), 'Kappl Holdernach Siedlung': (47.07024, 10.41187),
    'Kappl Ahlesbrücke': (47.06823, 10.39730), 'Kappl Brandau': (47.06504, 10.38777), 'Kappl Lochau': (47.06268, 10.38033),
    'Kappl Dorf': (47.06333, 10.37589), 'Kappl Bergbahn': (47.06032, 10.37452), 'Kappl Höferau': (47.05784, 10.36648),
    'Kappl Abzw Wiese': (47.05223, 10.35751), 'Kappl Nederle': (47.04818, 10.34472), 'Kappl Ulmich Brücke': (47.04475, 10.33932),
    'Kappl Gewerbepark': None, 'Ischgl Ebene': (47.03337, 10.32313), 'Ischgl Waldhof': (47.02818, 10.31477),
    'Ischgl Abzw Versahl': (47.02035, 10.30461), 'Ischgl Florianparkplatz': (47.01433, 10.29509), 'Ischgl Mehrzweckhaus': (47.01292, 10.29081),
    'Ischgl Tunnel Prenner': (47.01445, 10.29261), 'Ischgl Therme': (47.01365, 10.29028), 'Ischgl Silvrettabahn': (47.01094, 10.28802),
    'Ischgl Weiler Paznaun': (47.00760, 10.28323), 'Ischgl Ulrichshof': (47.00185, 10.27471), 'Mathon Ost': (46.98983, 10.24843),
    'Mathon West': (46.98815, 10.24425), 'Ischgl Wildpark Silvretta': (46.98561, 10.23670), 'Ischgl Valzur': (46.98392, 10.22776),
    'Ischgl Piel': (46.98013, 10.21625), 'Galtür Außertschafein': (46.97784, 10.21163), 'Galtür Tschafein': (46.97527, 10.20657),
    'Galtür Lenzahäuser': (46.97251, 10.20023), 'Galtür Zontaja': (46.97120, 10.19671), 'Galtür Gh Alpenrose': (46.96995, 10.19123),
    'Galtür Dorfplatz': (46.96845, 10.18725), 'Galtür Hotel Ballunspitze': (46.96753, 10.18174), 'Galtür Wirl/Birkhahnbahn': (46.96503, 10.16253),
}
NAMES = list(STOPS)
SKIP = None

GALTUER_12 = ['Ischgl Florianparkplatz', 'Ischgl Tunnel Prenner', 'Ischgl Therme', 'Ischgl Silvrettabahn', 'Ischgl Weiler Paznaun', 'Ischgl Ulrichshof',
              'Mathon Ost', 'Mathon West', 'Ischgl Wildpark Silvretta', 'Ischgl Valzur', 'Ischgl Piel', 'Galtür Außertschafein', 'Galtür Tschafein',
              'Galtür Lenzahäuser', 'Galtür Zontaja', 'Galtür Gh Alpenrose', 'Galtür Dorfplatz', 'Galtür Hotel Ballunspitze', 'Galtür Wirl/Birkhahnbahn']
ISCHGL_12 = GALTUER_12[::-1]
ISCHGL_12[16:] = ['Ischgl Therme', 'Ischgl Tunnel Prenner', 'Ischgl Florianparkplatz']
ISCHGL_12_MORNING = [s for s in ISCHGL_12 if s not in ('Ischgl Therme', 'Ischgl Florianparkplatz')]
GALTUER_260 = [n for n in NAMES if n != 'Landeck Flirstraße']
GALTUER_260_DAY = GALTUER_260[:GALTUER_260.index('Kappl Lochau')] + [SKIP] + GALTUER_260[GALTUER_260.index('Kappl Lochau'):]
LANDECK_260 = ISCHGL_12[:17] + ['Ischgl Mehrzweckhaus', 'Ischgl Tunnel Prenner', 'Ischgl Florianparkplatz', 'Ischgl Abzw Versahl', 'Ischgl Waldhof',
    'Ischgl Ebene', 'Kappl Gewerbepark', 'Kappl Ulmich Brücke', 'Kappl Nederle', 'Kappl Abzw Wiese', 'Kappl Höferau', 'Kappl Bergbahn', 'Kappl Dorf',
    'Kappl Lochau', SKIP, 'Kappl Brandau', 'Kappl Ahlesbrücke', 'Kappl Holdernach Siedlung', 'Kappl Abzw Holdernach', 'See Sesselebene', 'See Habigen',
    'See Schnatzerau', 'See Dorf/Bergbahn', 'See Elis', 'Kappl Seeberbrücke', 'Tobadill Wiesberg', 'Pians Abzw Silvretta', 'Pians Dorf', 'Pians Fa. Handl',
    'Grins Gurnau', 'Grins Graf', 'Landeck Stampfle', 'Landeck Flirstraße', 'Landeck Bruggen', 'Landeck Uni Campus', 'Landeck Zentrum',
    'Landeck Perjener Brücke', 'Landeck-Zams Bahnhof']
_dorf = LANDECK_260.index('Kappl Dorf')
LANDECK_260_MORNING = LANDECK_260[:_dorf] + [SKIP] + LANDECK_260[_dorf:]
# Linie und Halte je Tabelle, in der Reihenfolge der PDFs
TABLES = [('12', [GALTUER_12] * 3), ('12', [ISCHGL_12_MORNING, ISCHGL_12, ISCHGL_12]),
          ('260', [GALTUER_260_DAY]), ('260', [GALTUER_260]), ('260', [LANDECK_260_MORNING]), ('260', [LANDECK_260])]

# Schulfrei in Tirol (Ferien und Feiertage, 2026/27), gesetzliche Feiertage
SCHOOL_FREE = [('2026-12-08', '2026-12-08'), ('2026-12-24', '2027-01-06'), ('2027-02-15', '2027-02-20'), ('2027-03-19', '2027-03-29')]
HOLIDAYS = ['2026-12-08', '2026-12-25', '2027-01-01', '2027-01-06', '2027-03-29']


def days(start, end):
    d, last = dt.date.fromisoformat(start), dt.date.fromisoformat(end)
    while d <= last:
        yield d
        d += dt.timedelta(1)


FREE = {d for a, b in SCHOOL_FREE for d in days(a, b)}


def service(ranges, runs=lambda d: True):
    """Verkehrstage als „1“/„0“ je Tag ab START."""
    spans = [(dt.date.fromisoformat(a), dt.date.fromisoformat(b)) for a, b in ranges]
    return ''.join('1' if any(a <= d <= b for a, b in spans) and runs(d) else '0' for d in days(START, END))


def workday(d): return d.weekday() < 5 and d.isoformat() not in HOLIDAYS
def school(d): return d.weekday() < 5 and d not in FREE


ALL, PEAK = (START, END), ('2026-12-19', '2027-04-11')
SERVICES = {
    'daily': service([ALL]),
    '12/1': service([PEAK]),
    '12/2': service([(START, '2027-04-11')]),
    '12/3': service([PEAK], lambda d: d.weekday() != 5),
    '12/4': service([('2026-12-19', END)]),
    '12/5': service([(START, '2026-12-18'), ('2027-04-12', END)]),
    '12/6': service([ALL], lambda d: d.weekday() == 2),
    '260/1,2': service([(START, '2026-12-11')], workday),
    '260/1,3': service([('2026-12-14', END)], workday),
    '260/4': service([ALL], lambda d: not school(d)),
    '260/5': service([ALL], school),
}


def times(text):
    out, now = [], None
    i = 0
    while i < len(text):
        c = text[i]
        if c == '(':
            j = text.index(')', i)
            now = int(text[i + 1:j])
            out.append(now)
            i = j
        elif c == '-':
            out.append(None)
        else:
            now += int(c, 36)
            out.append(now)
        i += 1
    return out


def main():
    raw = json.loads((TOOLS / 'resorts/ischgl.bus-raw.json').read_text())
    trips = []
    for (line, stops), page in zip(TABLES, raw, strict=True):
        for names, table in zip(stops, page, strict=True):
            for row in table:
                number, note, text = row.split('/')
                calls = [[NAMES.index(n), t] for n, t in zip(names, times(text), strict=True) if n and t is not None]
                if len(calls) < 2:
                    continue
                trip = {'line': line, 'service': f'{line}/{note}' if note else 'daily', 'calls': calls}
                # Hinweis a: Nach dem ersten Halt nur noch aussteigen (Nachtbus)
                if line == '12' and stops[0] is ISCHGL_12_MORNING and note == '6':
                    trip['exitOnly'] = True
                trips.append(trip)
    out = {
        'asOf': '2027-01-02', 'source': 'Paznauntaler Verkehrsunternehmen, ohne Gewähr', 'url': 'https://www.ischgl.com/de/winter/skibus',
        'start': START, 'end': END, 'valley': 'Ischgl Silvrettabahn',
        'stops': [{'name': n, **({'lat': p[0], 'lon': p[1]} if p else {})} for n, p in STOPS.items()],
        'services': SERVICES, 'trips': trips,
    }
    text = json.dumps(out, ensure_ascii=False, separators=(',', ':'))
    OUT.write_text(text.replace('{"name"', '\n{"name"').replace('{"line"', '\n{"line"') + '\n')
    print(f'{len(trips)} Fahrten, {OUT.stat().st_size // 1024} KB')


if __name__ == '__main__':
    main()
