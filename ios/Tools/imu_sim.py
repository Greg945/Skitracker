#!/usr/bin/env python3
"""Synthetische Abfahrt mit Bewegungssensoren (IMU) und bekannter Wahrheit, für die Sensorfusion.

Nach dem Vorbild von `Tools/reference_pipeline/skitrack/sim.py`, aber nur mit der Standardbibliothek
und im Format der App:
  <name>.skireplay   JSON Lines wie immer (location 1 Hz, altitude 1 Hz) plus Wahrheitszeilen
                     `truthPose` (10 Hz) und `truthTurn` (je Schwung), die die App überspringt.
                     Schlüssel dürfen nicht mit anderen Typen kollidieren (z. B. „n“ = Anzahl bei motion).
  <name>.skimotion   binäre IMU-Rohdaten (FUSION_PLAN 4.3), 100 Hz, wie `LiveMotionSource` sie schreibt.

Szenario (FUSION_PLAN Phase 0): iPhone aufrecht in der Brusttasche (y oben, Display nach vorn),
20 s Stand, 120 s Abfahrt mit Schwüngen (Wellenlänge 50 m, Ausladung 5 m, Hang 17°), 10 s Stand.
Zweites Szenario `ischgl_fusion_lift` (50 Hz): 40 s Sessellift (3 m/s, steigt 1 m/s, iPhone ruhig)
fließend in dieselbe Abfahrt. Apples Lage hat einen Kippfehler zur scheinbaren Schwerkraft (`APPLE_TILT`).
Der Oberkörper dreht nur zu 35 % mit der Fahrtrichtung und lehnt sich in die Kurve.
IMU mit Bias und Vibration, GPS 1 Hz mit Gauss-Markov-Fehler (τ 20 s), Ausfall 70–80 s,
Ausreißer bei 40 s und 95 s, Barometer 1 Hz.

Koordinaten: ENU (Ost, Nord, Oben). Gerätesystem wie CoreMotion: x rechts, y oben (Längsachse),
z aus dem Display. CoreMotion-Werte: gravity + userAcceleration = −f/g0 (in g), f = spezifische
Kraft; attitude = Drehung Gerät → Referenz (xArbitraryZVertical: z senkrecht, Nordrichtung beliebig).

Aufruf über `python3 Tools/make_replay.py --fusion`.
"""
import json
import math
import random
import struct
from datetime import datetime, timedelta, timezone

G0 = 9.80665
A_WGS = 6378137.0
F_WGS = 1 / 298.257223563
E2 = F_WGS * (2 - F_WGS)


# --- kleine Vektor-/Matrixhilfen (3×3 als Liste von Zeilen) ------------------------------
def mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]


def mat_t(a):
    return [[a[j][i] for j in range(3)] for i in range(3)]


def mat_vec(a, v):
    return [a[i][0] * v[0] + a[i][1] * v[1] + a[i][2] * v[2] for i in range(3)]


def so3_exp(w):
    x, y, z = w
    th2 = x * x + y * y + z * z
    K = [[0, -z, y], [z, 0, -x], [-y, x, 0]]
    K2 = mat_mul(K, K)
    if th2 < 1e-16:
        a, b = 1.0, 0.5
    else:
        th = math.sqrt(th2)
        a, b = math.sin(th) / th, (1 - math.cos(th)) / th2
    return [[(1 if i == j else 0) + a * K[i][j] + b * K2[i][j] for j in range(3)] for i in range(3)]


def so3_log(R):
    c = max(-1.0, min(1.0, (R[0][0] + R[1][1] + R[2][2] - 1) / 2))
    th = math.acos(c)
    w = [R[2][1] - R[1][2], R[0][2] - R[2][0], R[1][0] - R[0][1]]
    k = 0.5 if th < 1e-7 else th / (2 * math.sin(th))
    return [k * x for x in w]


def rot_z(a):
    c, s = math.cos(a), math.sin(a)
    return [[c, -s, 0], [s, c, 0], [0, 0, 1.0]]


def quat_from_R(m):
    """Hamilton-Quaternion (x, y, z, w) zu einer Rotationsmatrix."""
    tr = m[0][0] + m[1][1] + m[2][2]
    if tr > 0:
        s = math.sqrt(tr + 1.0) * 2
        w, x, y, z = 0.25 * s, (m[2][1] - m[1][2]) / s, (m[0][2] - m[2][0]) / s, (m[1][0] - m[0][1]) / s
    elif m[0][0] > m[1][1] and m[0][0] > m[2][2]:
        s = math.sqrt(1.0 + m[0][0] - m[1][1] - m[2][2]) * 2
        w, x, y, z = (m[2][1] - m[1][2]) / s, 0.25 * s, (m[0][1] + m[1][0]) / s, (m[0][2] + m[2][0]) / s
    elif m[1][1] > m[2][2]:
        s = math.sqrt(1.0 + m[1][1] - m[0][0] - m[2][2]) * 2
        w, x, y, z = (m[0][2] - m[2][0]) / s, (m[0][1] + m[1][0]) / s, 0.25 * s, (m[1][2] + m[2][1]) / s
    else:
        s = math.sqrt(1.0 + m[2][2] - m[0][0] - m[1][1]) * 2
        w, x, y, z = (m[1][0] - m[0][1]) / s, (m[0][2] + m[2][0]) / s, (m[1][2] + m[2][1]) / s, 0.25 * s
    return x, y, z, w


def euler_zyx(R):
    yaw = math.atan2(R[1][0], R[0][0])
    pitch = -math.asin(max(-1.0, min(1.0, R[2][0])))
    roll = math.atan2(R[2][1], R[2][2])
    return roll, pitch, yaw


# --- Geodäsie ------------------------------------------------------------------------------
def lla_to_ecef(lat, lon, h):
    la, lo = math.radians(lat), math.radians(lon)
    s = math.sin(la)
    n = A_WGS / math.sqrt(1 - E2 * s * s)
    return [(n + h) * math.cos(la) * math.cos(lo), (n + h) * math.cos(la) * math.sin(lo), (n * (1 - E2) + h) * s]


def ecef_to_lla(x, y, z):
    lon = math.atan2(y, x)
    p = math.hypot(x, y)
    lat = math.atan2(z, p * (1 - E2))
    h = 0.0
    for _ in range(6):
        s = math.sin(lat)
        n = A_WGS / math.sqrt(1 - E2 * s * s)
        h = p / math.cos(lat) - n
        lat = math.atan2(z, p * (1 - E2 * n / (n + h)))
    return math.degrees(lat), math.degrees(lon), h


class Frame:
    def __init__(self, lat0, lon0, h0):
        self.o = lla_to_ecef(lat0, lon0, h0)
        la, lo = math.radians(lat0), math.radians(lon0)
        self.M = [[-math.sin(lo), math.cos(lo), 0.0],
                  [-math.sin(la) * math.cos(lo), -math.sin(la) * math.sin(lo), math.cos(la)],
                  [math.cos(la) * math.cos(lo), math.cos(la) * math.sin(lo), math.sin(la)]]

    def to_lla(self, e, n, u):
        Mt = mat_t(self.M)
        d = mat_vec(Mt, [e, n, u])
        return ecef_to_lla(self.o[0] + d[0], self.o[1] + d[1], self.o[2] + d[2])


def normal_gravity(lat, h):
    s2 = math.sin(math.radians(lat)) ** 2
    g0 = 9.7803253359 * (1 + 0.00193185265241 * s2) / math.sqrt(1 - 0.00669437999013 * s2)
    return g0 - 3.086e-6 * h


def smoothstep(x):
    x = min(1.0, max(0.0, x))
    return x ** 3 * (10 - 15 * x + 6 * x * x)


# --- Simulation ----------------------------------------------------------------------------
# Anteil, mit dem der Oberkörper (und damit das iPhone) die Fahrtrichtung mitdreht.
BODY_TURN = 0.35
# Kippfehler der Apple-Lage (FUSION_PLAN 10, Nacharbeit): Lage-Filter ziehen in langen Kurven zur
# scheinbaren Schwerkraft. Anteil 15 % des Querlast-Winkels, Tiefpass 3 s, dazu Rauschen 0,3°
# (Gauss-Markov, τ 1 s; echtes Apple-Rauschen ist niederfrequent, nicht weiß).
APPLE_TILT = dict(share=0.15, tau=3.0, noiseDeg=0.3, noiseTau=1.0)

def simulate(seed=1, t_static0=20.0, t_run=120.0, t_static1=10.0, vmax=12.0, outage=(70.0, 80.0),
             outliers=((40.0, (25.0, 0.0, 0.0)), (95.0, (0.0, -30.0, 5.0))),
             origin=(46.9725, 10.2990, 2720.0), azimuth_deg=20.0, imu_rate=100.0,
             lift=None, apple_tilt=APPLE_TILT):
    """`lift`: statt des Stands am Anfang eine Sesselliftfahrt (dict speed, climb in m/s): iPhone ruhig,
    in Fahrt und steigend, danach fließend in die Abfahrt (`t_static0` = Dauer der Liftfahrt).
    `apple_tilt`: Fehler der Apple-Lage im Kippen (siehe `APPLE_TILT`), None = perfekte Neigung."""
    rng = random.Random(seed)
    rng_att = random.Random(seed + 7)          # eigener Zufall: GPS-Fehler bleiben wie ohne Lagefehler
    fine = 4                                   # interne Schritte je IMU-Messung
    dt = 1.0 / (imu_rate * fine)
    T = t_static0 + t_run + t_static1
    n = int(round(T / dt)) + 1
    frame = Frame(*origin)
    g = normal_gravity(origin[0], origin[2])
    az = math.radians(azimuth_deg)
    d_fall = (math.sin(az), math.cos(az))
    d_lat = (math.cos(az), -math.sin(az))
    lam = 50.0

    t = [i * dt for i in range(n)]
    s, pos = 0.0, []
    if lift is None:
        for ti in t:
            v = vmax * smoothstep((ti - t_static0) / 12) * smoothstep((t_static0 + t_run - ti) / 8)
            s += v * dt
            amp = 5.0 * smoothstep(s / 30)
            y = amp * math.sin(2 * math.pi * s / lam)
            pos.append((s * d_fall[0] + y * d_lat[0], s * d_fall[1] + y * d_lat[1],
                        -s * math.tan(math.radians(17)) + 3 * math.sin(s / 50)))
    else:
        # Lift: gerade, gleichmäßig steigend; ab `t_static0` fließend in die Abfahrt (keine Stufe in v)
        v_lift, climb = lift["speed"], lift["climb"]
        z, s_run = 0.0, 0.0
        for ti in t:
            b = smoothstep((ti - t_static0) / 4)             # 0 im Lift, 1 in der Abfahrt
            v = (v_lift + (vmax - v_lift) * smoothstep((ti - t_static0) / 12)) * smoothstep((t_static0 + t_run - ti) / 8)
            s += v * dt
            if ti >= t_static0:
                s_run += v * dt
            vz_run = -v * (math.tan(math.radians(17)) - 3 / 50 * math.cos(s_run / 50))
            z += ((1 - b) * climb + b * vz_run) * dt
            amp = 5.0 * smoothstep(s_run / 30)
            y = amp * math.sin(2 * math.pi * s_run / lam)
            pos.append((s * d_fall[0] + y * d_lat[0], s * d_fall[1] + y * d_lat[1], z))

    def diff(arr):
        out = []
        for i in range(len(arr)):
            a, b = max(0, i - 1), min(len(arr) - 1, i + 1)
            out.append(tuple((arr[b][k] - arr[a][k]) / ((b - a) * dt) for k in range(3)))
        return out

    vel = diff(pos)
    acc = diff(vel)

    # Lage des iPhones (wie sim.py): Oberkörper dreht teilweise mit, lehnt in die Kurve.
    Rs = []
    for i in range(n):
        vx, vy = vel[i][0], vel[i][1]
        sp = math.hypot(vx, vy)
        w = smoothstep(sp / 2)
        psi_v = math.atan2(vx, vy) if sp > 1e-6 else az
        dev = math.atan2(math.sin(psi_v - az), math.cos(psi_v - az))
        if lift is not None:                    # im Lift sitzt man still: kein Vorlehnen, kein Pendeln
            w *= smoothstep((t[i] - t_static0) / 4)
        psi = az + BODY_TURN * dev * w
        fwd = (math.sin(psi), math.cos(psi), 0.0)
        right = (math.cos(psi), -math.sin(psi), 0.0)
        up = (0.0, 0.0, 1.0)
        a_lat = acc[i][0] * right[0] + acc[i][1] * right[1]
        phi = 0.6 * math.atan2(a_lat, g)
        th = math.radians(12) * w + math.radians(3) * math.sin(2 * math.pi * 0.7 * t[i]) * w
        u1 = [math.cos(th) * up[k] + math.sin(th) * fwd[k] for k in range(3)]
        f1 = [math.cos(th) * fwd[k] - math.sin(th) * up[k] for k in range(3)]
        u2 = [math.cos(phi) * u1[k] + math.sin(phi) * right[k] for k in range(3)]
        r2 = [math.cos(phi) * right[k] - math.sin(phi) * u1[k] for k in range(3)]
        # Spalten = Geräteachsen x, y, z in ENU: x = −rechts', y = oben', z = vorn (Display)
        Rs.append([[-r2[k], u2[k], f1[k]] for k in range(3)])

    # IMU mit 100 Hz
    ba = (0.06, -0.09, 0.12)
    bg = (0.012, -0.007, 0.009)
    psi_ref = 1.1                               # Nordrichtung der Referenz ist beliebig
    drift = 0.0015                              # rad/s: langsame Gier-Drift der Apple-Lage
    imu = []
    # Fehler der Apple-Lage im Kippen (Rotationsvektor im ENU-System): zieht in Kurven Richtung
    # scheinbare Schwerkraft (Tiefpass auf den Kippwinkel der spezifischen Kraft), dazu langsames Rauschen.
    tilt_err = [0.0, 0.0]
    tilt_noise = [0.0, 0.0]
    dt_imu = fine * dt
    for i in range(fine, n - fine, fine):
        R = Rs[i]
        Rt = mat_t(R)
        w_true = [x / (2 * dt) for x in so3_log(mat_mul(mat_t(Rs[i - 1]), Rs[i + 1]))]
        f_n = [acc[i][0], acc[i][1], acc[i][2] + g]
        f_b = mat_vec(Rt, f_n)
        sp = math.hypot(vel[i][0], vel[i][1])
        vib = sp / vmax
        if lift is not None and t[i] < t_static0:
            vib = 0.02                          # Sessel: ruhig
        f_m = [f_b[k] + ba[k] + rng.gauss(0, 0.02) + vib * rng.gauss(0, 1.0) for k in range(3)]
        w_m = [w_true[k] + bg[k] + rng.gauss(0, 0.002) + vib * rng.gauss(0, 0.12) for k in range(3)]
        # Apple-Lage: wahre Lage, Referenz um psi_ref + Drift gedreht, dazu kleines Zittern
        R_true = R
        if apple_tilt is not None:
            # Drehung, die die Senkrechte auf die scheinbare Schwerkraft kippt: (−f_N, f_E)/f_U (klein).
            # Apples Lage hält dann die scheinbare Schwerkraft für senkrecht: Fehler = Gegendrehung.
            app = [math.atan2(-f_n[1], f_n[2]), math.atan2(f_n[0], f_n[2])]
            a = dt_imu / (apple_tilt["tau"] + dt_imu)
            phi_n = math.exp(-dt_imu / apple_tilt["noiseTau"])
            for k in range(2):
                tilt_err[k] += a * (-apple_tilt["share"] * app[k] - tilt_err[k])
                tilt_noise[k] = phi_n * tilt_noise[k] + math.sqrt(1 - phi_n ** 2) * rng_att.gauss(
                    0, math.radians(apple_tilt["noiseDeg"]))
            R = mat_mul(so3_exp([tilt_err[0] + tilt_noise[0], tilt_err[1] + tilt_noise[1], 0.0]), R)
        R_app = mat_mul(rot_z(psi_ref + drift * t[i]), R)
        R = R_true
        R_app = mat_mul(R_app, so3_exp([rng.gauss(0, 0.002) for _ in range(3)]))
        total = [-x / G0 for x in f_m]          # gravity + userAcceleration (g)
        imu.append((t[i], total, w_m, quat_from_R(R_app)))

    # GPS 1 Hz
    phi_gm = math.exp(-1.0 / 20.0)
    sig_gm = (2.0, 2.0, 4.0)
    e = [rng.gauss(0, s_) for s_ in sig_gm]
    fixes = []
    tf = 4.3
    while tf < T - 0.5:
        e = [phi_gm * e[k] + math.sqrt(1 - phi_gm ** 2) * rng.gauss(0, sig_gm[k]) for k in range(3)]
        if outage[0] <= tf <= outage[1]:
            tf += 1.0
            continue
        i = int(round(tf / dt))
        err = [e[k] + rng.gauss(0, (0.7, 0.7, 1.5)[k]) for k in range(3)]
        for t_out, off in outliers:
            if abs(tf - t_out) < 0.5:
                err = [err[k] + off[k] for k in range(3)]
        p = [pos[i][k] + err[k] for k in range(3)]
        lat, lon, alt = frame.to_lla(*p)
        sp_true = math.hypot(vel[i][0], vel[i][1])
        speed = max(0.0, sp_true + rng.gauss(0, 0.15))
        cacc = min(math.degrees(0.3 / max(speed, 0.3)), 60)
        course = None
        if speed >= 0.3:
            course = (math.degrees(math.atan2(vel[i][0], vel[i][1])) + rng.gauss(0, 1) * cacc) % 360
        fixes.append(dict(t=tf, lat=lat, lon=lon, alt=alt, hAcc=3.0 + rng.random(), vAcc=6.0,
                          speed=speed, speedAcc=0.3, course=course, courseAcc=1.5 * cacc if course is not None else None))
        tf += 1.0

    # Barometer 1 Hz (relativ zum Start, kleine Drift)
    baro = []
    tb, drift_b = 0.5, 0.0
    while tb < T - 0.5:
        i = int(round(tb / dt))
        drift_b += rng.gauss(0, 0.02)
        baro.append((tb, pos[i][2] - pos[0][2] + drift_b + rng.gauss(0, 0.1)))
        tb += 1.0

    # Wahrheit: Lage/Bahn 10 Hz und Schwünge
    poses = []
    step = int(round(0.1 / dt))
    for i in range(0, n, step):
        lat, lon, alt = frame.to_lla(*pos[i])
        roll, pitch, yaw = euler_zyx(Rs[i])
        poses.append(dict(t=t[i], east=pos[i][0], north=pos[i][1], up=pos[i][2], lat=lat, lon=lon, alt=alt,
                          vE=vel[i][0], vN=vel[i][1], vU=vel[i][2],
                          roll=math.degrees(roll), pitch=math.degrees(pitch), yaw=math.degrees(yaw)))

    turns = truth_turns(t, vel, acc, g)
    return dict(imu=imu, fixes=fixes, baro=baro, poses=poses, turns=turns, frame=frame, origin=origin,
                T=T, ba=ba, bg=bg, g=g)


def truth_turns(t, vel, acc, g):
    """Schwünge der wahren Bahn: zwischen zwei Vorzeichenwechseln der Querbeschleunigung
    (= Kantenwechsel). Nur Schwünge mit mindestens 10° Kurvenlage (Anfang und Ende sind flach)."""
    lat_acc = []
    for i in range(len(t)):
        vx, vy = vel[i][0], vel[i][1]
        sp = math.hypot(vx, vy)
        a = (vx * acc[i][1] - vy * acc[i][0]) / sp if sp > 0.5 else 0.0   # positiv = Linkskurve
        lat_acc.append((sp, a))
    crossings = [i for i in range(1, len(t)) if (lat_acc[i - 1][1] > 0) != (lat_acc[i][1] > 0)
                 and lat_acc[i][0] > 2.0]
    turns = []
    for a, b in zip(crossings, crossings[1:]):
        seg = lat_acc[a:b]
        peak = max(seg, key=lambda x: abs(x[1]))
        lean = math.degrees(math.atan(abs(peak[1]) / g))
        if lean < 10:
            continue
        mid = (a + b) // 2
        sp_mid, a_mid = lat_acc[mid]
        turns.append(dict(start=t[a], end=t[b], direction="left" if peak[1] > 0 else "right",
                          lean=lean, radius=sp_mid ** 2 / max(abs(a_mid), 1e-6),
                          speedIn=lat_acc[a][0], speedOut=lat_acc[b][0]))
    return turns


# --- Ausgabe ----------------------------------------------------------------------------------
def write(sim, replay_path, motion_path, name, start, uptime0=50_000.0, seed=1, rate=100.0):
    rng = random.Random(seed + 1)
    motion_file = motion_path.rsplit("/", 1)[-1]
    header = {"type": "header", "version": 1, "name": name,
              "startDate": start.isoformat().replace("+00:00", "Z"), "source": "synthetic",
              "seed": seed, "imuFile": motion_file,
              "truthOrigin": list(sim["origin"])}
    lines = [json.dumps(header, ensure_ascii=False, separators=(",", ":"))]
    events = []
    for f in sim["fixes"]:
        rec = {"t": round(f["t"], 3), "type": "location", "lat": round(f["lat"], 8), "lon": round(f["lon"], 8),
               "alt": round(f["alt"], 2), "hAcc": round(f["hAcc"], 2), "vAcc": f["vAcc"],
               "speed": round(f["speed"], 3), "speedAcc": f["speedAcc"]}
        if f["course"] is not None:
            rec["course"] = round(f["course"], 1)
            rec["courseAcc"] = round(f["courseAcc"], 1)
        events.append((f["t"], rec))
    for tb, rel in sim["baro"]:
        events.append((tb, {"t": round(tb, 3), "type": "altitude", "rel": round(rel, 3)}))
    for p in sim["poses"]:
        events.append((p["t"], {"t": round(p["t"], 3), "type": "truthPose",
                                **{k: round(v, 8 if k in ("lat", "lon") else 4) for k, v in p.items() if k != "t"}}))
    for tr in sim["turns"]:
        events.append((tr["start"], {"t": round(tr["start"], 3), "type": "truthTurn",
                                     "end": round(tr["end"], 3), "dir": tr["direction"],
                                     "lean": round(tr["lean"], 2), "radius": round(tr["radius"], 2),
                                     "speedIn": round(tr["speedIn"], 3), "speedOut": round(tr["speedOut"], 3)}))
    events.sort(key=lambda x: x[0])
    lines += [json.dumps(e, separators=(",", ":")) for _, e in events]
    with open(replay_path, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")

    # .skimotion: Kopf, dann Blöcke à 1 s (FUSION_PLAN 4.3, Format siehe ImuFileCodec.swift)
    ref_start = (start - datetime(2001, 1, 1, tzinfo=timezone.utc)).total_seconds()
    out = bytearray(b"SKIM")
    out += struct.pack("<HHfd", 1, 0, rate, ref_start)
    imu = sim["imu"]
    i = 0
    while i < len(imu):
        per = int(rate)
        block = imu[i:i + per]
        i += per
        t_last = block[-1][0]
        anchor_uptime = uptime0 + t_last + 0.004            # Bündeln kurz nach der letzten Messung
        anchor_date = ref_start + t_last + 0.004 + rng.gauss(0, 0.002)
        payload = bytearray(struct.pack("<ddI", anchor_date, anchor_uptime, len(block)))
        for (ts, total, w, q) in block:
            payload += struct.pack("<f", (uptime0 + ts) - anchor_uptime)
            payload += struct.pack("<3f", *total)
            payload += struct.pack("<3f", *w)
            payload += struct.pack("<4f", *q)
        out += struct.pack("<BI", 0, len(payload))
        out += payload
    with open(motion_path, "wb") as fh:
        fh.write(out)
    print(f"{replay_path}: {len(lines) - 1} Zeilen, {len(sim['turns'])} Soll-Schwünge")
    print(f"{motion_path}: {len(imu)} IMU-Messungen, {len(out) / 1024:.0f} KB")


def make_fusion_demo(directory):
    sim = simulate()
    start = datetime(2026, 1, 20, 9, 0, tzinfo=timezone.utc)
    write(sim, f"{directory}/ischgl_fusion_demo.skireplay", f"{directory}/ischgl_fusion_demo.skimotion",
          "Ischgl – Fusion-Demo (Abfahrt mit IMU)", start)
    # Sessellift (40 s, 3 m/s, steigt 1 m/s, iPhone ruhig) direkt in die Abfahrt, 50 Hz
    # Seed 5: roher GPS-Fehler wie bei der Demo (≈ 3 m RMS); mit Seed 1 läge er hier bei 4 m, und den
    # langsamen GPS-Fehler kann keine Fusion entfernen (FUSION_PLAN 10, Phase 3).
    lift = simulate(seed=5, t_static0=40.0, outage=(90.0, 100.0),
                    outliers=((60.0, (25.0, 0.0, 0.0)), (115.0, (0.0, -30.0, 5.0))),
                    imu_rate=50.0, lift=dict(speed=3.0, climb=1.0))
    write(lift, f"{directory}/ischgl_fusion_lift.skireplay", f"{directory}/ischgl_fusion_lift.skimotion",
          "Ischgl – Fusion-Demo (Sessellift in die Abfahrt)", start + timedelta(hours=1), seed=5, rate=50.0)


if __name__ == "__main__":
    make_fusion_demo("Skitracker/Resources/Replays")
