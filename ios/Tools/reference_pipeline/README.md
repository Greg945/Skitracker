# SkiTrack – Offline-Pipeline

Python-Umgebung: `.venv` (numpy, pandas, scipy, matplotlib).

| Befehl | Zweck |
|---|---|
| `.\pull_sessions.ps1` | Aufnahmen vom Handy nach `data\` holen |
| `.venv\Scripts\python report.py data\<session>` | Qualitätsbericht: Raten, Lücken, GNSS-Güte |
| `.venv\Scripts\python run_fusion.py data\<session>` | ESKF + Glättung → `trajectory.csv`, `trajectory.gpx`, `fusion.png` |
| `.venv\Scripts\python make_map.py data\<session>` | Interaktive Karte → `map.html` (im Browser öffnen) |
| `.venv\Scripts\python outage_test.py data\<session>` | GNSS-Ausfalltest auf echten Daten |
| `.venv\Scripts\python eval_sim.py [seed]` | Test an simulierter Abfahrt mit bekannter Wahrheit |

## Module (`skitrack/`)

- `io.py` – Aufnahme einlesen (auch abgebrochene gzip-Dateien)
- `imu.py` – 100-Hz-Raster mit **Preintegration** der 500-Hz-Rohdaten (ohne Coning-/Sculling-Fehler), Stillstandserkennung
- `gnss.py` – Fixes → ENU-Messungen mit Kovarianzen (Position, Geschwindigkeit aus Tempo + Kurs)
- `baseline.py` – nur GNSS: Kalman-Filter mit konstanter Beschleunigung + RTS
- `eskf.py` – Error-State-EKF (15 Zustände), ZUPT/ZARU, Yaw-Suche, RTS über Knoten
- `sim.py` – simulierte Abfahrt (Handy in Brusttasche, Vibration, Bias, GNSS-Ausfall, Ausreißer)
- `geo.py`, `rot.py` – Koordinaten und Rotationen

## Für eine gute Aufnahme

1. Start, Handy **30 s ruhig** hinlegen (Lage + Gyro-Bias)
2. Handy fest in die Tasche, dann losfahren – die Startrichtung findet die Yaw-Suche selbst
3. An Liftstationen kurz stehen bleiben, Marker setzen
