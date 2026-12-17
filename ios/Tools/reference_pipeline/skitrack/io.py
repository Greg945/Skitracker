"""Einlesen einer Aufnahme der SkiTrack-Logger-App.

Eine Session ist ein Ordner mit meta.json und je einer CSV(.gz)-Datei pro Datenstrom.
Alle Zeitstempel t_ns liegen auf derselben Uhr (elapsedRealtimeNanos). Zusätzlich wird
eine Spalte t (Sekunden seit Session-Start) angelegt.

Abgebrochene Aufnahmen (App beendet, gzip ohne Abschluss) werden bis zur letzten
vollständigen Zeile gelesen.
"""
from __future__ import annotations

import gzip
import io
import json
import zlib
from dataclasses import dataclass, field
from pathlib import Path

import pandas as pd


def _read_text(path: Path) -> str:
    raw = path.read_bytes()
    if path.suffix != ".gz":
        return raw.decode("utf-8", errors="replace")
    try:
        return gzip.decompress(raw).decode("utf-8", errors="replace")
    except (EOFError, OSError, zlib.error):
        # unvollständiger/beschädigter gzip-Strom: stückweise dekomprimieren und
        # alles bis zur ersten defekten Stelle behalten
        d = zlib.decompressobj(16 + zlib.MAX_WBITS)
        parts: list[bytes] = []
        step = 1 << 14
        for i in range(0, len(raw), step):
            backup = d.copy()
            try:
                parts.append(d.decompress(raw[i : i + step]))
            except zlib.error:
                # defekter Block: ab Blockanfang byteweise, um nichts Gültiges zu verlieren
                d = backup
                for j in range(i, min(i + step, len(raw))):
                    try:
                        parts.append(d.decompress(raw[j : j + 1]))
                    except zlib.error:
                        break
                break
        return b"".join(parts).decode("utf-8", errors="replace")


def read_stream(path: Path) -> pd.DataFrame:
    text = _read_text(path)
    # letzte, evtl. abgeschnittene Zeile verwerfen
    if text and not text.endswith("\n"):
        text = text[: text.rfind("\n") + 1]
    if not text.strip():
        return pd.DataFrame()
    df = pd.read_csv(io.StringIO(text), on_bad_lines="skip", low_memory=False)
    return df


@dataclass
class Session:
    path: Path
    meta: dict
    streams: dict[str, pd.DataFrame] = field(default_factory=dict)

    @property
    def t0_ns(self) -> int:
        return int(self.meta.get("start_elapsed_ns", 0))

    def __getitem__(self, name: str) -> pd.DataFrame:
        return self.streams[name]

    def __contains__(self, name: str) -> bool:
        return name in self.streams and not self.streams[name].empty

    def names(self) -> list[str]:
        return sorted(self.streams)


def load_session(path: str | Path) -> Session:
    path = Path(path)
    meta_file = path / "meta.json"
    meta = json.loads(meta_file.read_text(encoding="utf-8")) if meta_file.exists() else {}
    s = Session(path=path, meta=meta)

    for f in sorted(path.iterdir()):
        if not (f.name.endswith(".csv") or f.name.endswith(".csv.gz")):
            continue
        name = f.name.removesuffix(".gz").removesuffix(".csv")
        df = read_stream(f)
        if "t_ns" in df.columns and not df.empty:
            df = df[pd.to_numeric(df["t_ns"], errors="coerce").notna()].copy()
            df["t_ns"] = df["t_ns"].astype("int64")
            if name != "gnss_raw":  # Rohdaten: mehrere Zeilen pro Epoche, Reihenfolge behalten
                df = df.sort_values("t_ns", kind="stable")
            t0 = s.t0_ns or int(df["t_ns"].iloc[0])
            df["t"] = (df["t_ns"] - t0) / 1e9
        s.streams[name] = df.reset_index(drop=True)
    return s
