"""Error-State-Kalman-Filter (INS/GNSS, lose gekoppelt) mit ZUPT/ZARU und RTS-Glättung.

Nominalzustand: p, v (ENU), R (Handy→ENU), ba, bg
Fehlerzustand (15): δp, δv, δθ (lokal, Handy-System), δba, δbg

Ablauf
  1. IMU vorintegrieren (imu.py), Stillstand erkennen
  2. Initiale Lage: Roll/Pitch aus Schwerkraft im Stillstand, Gyro-Bias aus Mittelwert
  3. Yaw unbekannt (Handy in der Tasche) → mehrere Hypothesen kurz durchrechnen,
     die mit der besten GNSS-Übereinstimmung gewinnt
  4. Vorwärtsfilter, speichert Knoten (5 Hz + jede Messung) für die Glättung
  5. RTS rückwärts über die Knoten, Korrektur auf die 100-Hz-Bahn interpolieren
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from .geo import LocalFrame, normal_gravity
from .gnss import GnssMeas, frame_from_fixes, prepare_fixes
from .imu import ImuData, detect_static, prepare_imu, runs
from .rot import euler_zyx, rot_zyx, skew, so3_exp, so3_exp_batch

CHI2_999 = {1: 10.828, 2: 13.816, 3: 16.266}
I3 = np.eye(3)


@dataclass
class EskfConfig:
    imu_rate: float = 100.0
    # Rauschdichten (inkl. Vibration beim Skifahren – später per Allan-Varianz/Daten tunen)
    acc_noise: float = 0.1          # m/s²/√Hz
    gyro_noise: float = 0.005       # rad/s/√Hz
    acc_bias_rw: float = 1e-3       # m/s²/√s
    gyro_bias_rw: float = 2e-5      # rad/s/√s
    # Anfangsunsicherheiten
    init_roll_pitch_deg: float = 2.0
    init_yaw_deg: float = 20.0
    init_vel: float = 0.1
    init_acc_bias: float = 0.15
    init_gyro_bias: float = 0.005
    # GNSS
    gnss_pos_scale: float = 1.0     # σ = scale · Android-Genauigkeit
    gnss_use_vel: bool = True
    max_consecutive_rejects: int = 5
    # Stillstand
    zupt_sigma: float = 0.03        # m/s
    zaru_sigma: float = 0.003       # rad/s
    zupt_rate: float = 5.0
    zupt_max_gnss_speed: float = 1.0
    # Glättung / Yaw-Suche
    node_rate: float = 5.0
    yaw_hypotheses: int = 12
    yaw_window_after_motion_s: float = 45.0


@dataclass
class Init:
    i0: int
    roll: float
    pitch: float
    bg: np.ndarray
    p0: np.ndarray
    sig_p0: np.ndarray


@dataclass
class FusionResult:
    smoothed: pd.DataFrame
    forward: pd.DataFrame
    frame: LocalFrame
    gnss: GnssMeas
    imu: ImuData
    static: np.ndarray
    yaw0_deg: float
    yaw_scores: dict
    stats: dict = field(default_factory=dict)


class Eskf:
    def __init__(self, cfg: EskfConfig, g: float):
        self.cfg = cfg
        self.g_n = np.array([0.0, 0.0, -g])
        self.p = np.zeros(3)
        self.v = np.zeros(3)
        self.R = np.eye(3)
        self.ba = np.zeros(3)
        self.bg = np.zeros(3)
        self.P = np.eye(15)

    def predict(self, dtheta, dv, dp, dt) -> np.ndarray:
        c = self.cfg
        dth = dtheta - self.bg * dt
        dvb = dv - self.ba * dt
        dpb = dp - 0.5 * self.ba * dt * dt
        R = self.R
        self.p = self.p + self.v * dt + R @ dpb + 0.5 * self.g_n * dt * dt
        self.v = self.v + R @ dvb + self.g_n * dt
        dR = so3_exp(dth)
        self.R = R @ dR

        F = np.eye(15)
        F[0:3, 3:6] = I3 * dt
        F[0:3, 6:9] = -R @ skew(dpb)
        F[0:3, 9:12] = -0.5 * R * dt * dt
        F[3:6, 6:9] = -R @ skew(dvb)
        F[3:6, 9:12] = -R * dt
        F[6:9, 6:9] = dR.T
        F[6:9, 12:15] = -I3 * dt
        q = np.empty(15)
        q[0:3] = 0.0
        q[3:6] = c.acc_noise ** 2 * dt
        q[6:9] = c.gyro_noise ** 2 * dt
        q[9:12] = c.acc_bias_rw ** 2 * dt
        q[12:15] = c.gyro_bias_rw ** 2 * dt
        P = F @ self.P @ F.T
        P[np.diag_indices(15)] += q
        self.P = P
        return F

    def update(self, y, H, Rm, gate: bool):
        P = self.P
        PHt = P @ H.T
        S = H @ PHt + Rm
        Sinv = np.linalg.inv(S)
        nis = float(y @ Sinv @ y)
        if gate and nis > CHI2_999[len(y)]:
            return None, nis, S
        K = PHt @ Sinv
        dx = K @ y
        IKH = np.eye(15) - K @ H
        self.P = IKH @ P @ IKH.T + K @ Rm @ K.T
        self.p = self.p + dx[0:3]
        self.v = self.v + dx[3:6]
        self.R = self.R @ so3_exp(dx[6:9])
        self.ba = self.ba + dx[9:12]
        self.bg = self.bg + dx[12:15]
        return dx, nis, S


# ---------------------------------------------------------------------------
def initialize(imu: ImuData, g: GnssMeas, static: np.ndarray) -> Init:
    rate = imu.rate
    seg = None
    for a, b in runs(static):
        if b - a >= rate * 1.0:
            seg = (a, b)
            break
    if seg is None:
        seg = (0, int(rate))
    a, b = seg
    f = imu.acc[a:b].mean(axis=0)
    bg = imu.gyro[a:b].mean(axis=0) if seg is not None else np.zeros(3)
    roll = math.atan2(f[1], f[2])
    pitch = math.atan2(-f[0], math.hypot(f[1], f[2]))
    t_a = imu.edges[a]
    k = int(np.searchsorted(g.t, t_a - 2.0))
    k = min(k, len(g.t) - 1)
    if abs(g.t[k] - t_a) < 5.0:
        p0, sig = g.pos[k].copy(), g.sig_pos[k].copy()
    else:   # noch kein Fix → Position grob, wird beim ersten Fix gesetzt
        p0, sig = g.pos[k].copy(), np.array([1e3, 1e3, 1e3])
    return Init(i0=a, roll=roll, pitch=pitch, bg=bg, p0=p0, sig_p0=sig)


def _zupt_allowed(imu: ImuData, g: GnssMeas, static: np.ndarray, max_speed: float) -> np.ndarray:
    """Stillstand nur, wenn GNSS nicht dagegen spricht (Sessellift: ruhig, aber in Fahrt!)."""
    t = imu.edges[1:]
    k = np.clip(np.searchsorted(g.t, t), 1, len(g.t) - 1)
    k = np.where(np.abs(g.t[k - 1] - t) < np.abs(g.t[k] - t), k - 1, k)
    near = np.abs(g.t[k] - t) < 2.0
    sp = g.speed[k]
    slow = ~near | np.isnan(sp) | (sp < max_speed)
    return static & slow


class _Run:
    """Ein Durchlauf des Vorwärtsfilters (optional mit Speicherung für die Glättung)."""

    def __init__(self):
        self.score = 0.0
        self.stats = {"gnss_pos_ok": 0, "gnss_pos_rej": 0, "gnss_vel_ok": 0, "gnss_vel_rej": 0, "zupt": 0}
        self.node_t, self.node_Pm, self.node_Pp, self.node_Phi, self.node_d = [], [], [], [], []
        self.dense = []   # (t, p, v, R, ba, bg, node_index, P_diag)


def _run(imu: ImuData, g: GnssMeas, zupt_ok: np.ndarray, cfg: EskfConfig, init: Init, yaw: float,
         grav: float, store: bool, t_stop: float | None = None) -> _Run:
    f = Eskf(cfg, grav)
    f.R = rot_zyx(init.roll, init.pitch, yaw)
    f.p = init.p0.copy()
    f.bg = init.bg.copy()
    rp = math.radians(cfg.init_roll_pitch_deg)
    att_nav = np.diag([rp ** 2, rp ** 2, math.radians(cfg.init_yaw_deg) ** 2])
    P = np.zeros((15, 15))
    P[0:3, 0:3] = np.diag(init.sig_p0 ** 2)
    P[3:6, 3:6] = I3 * cfg.init_vel ** 2
    P[6:9, 6:9] = f.R.T @ att_nav @ f.R          # Navigations- → Körpersystem
    P[9:12, 9:12] = I3 * cfg.init_acc_bias ** 2
    P[12:15, 12:15] = I3 * cfg.init_gyro_bias ** 2
    f.P = P

    out = _Run()
    rej = {"p": 0, "v": 0}
    Hp = np.zeros((3, 15)); Hp[:, 0:3] = I3
    Hv = np.zeros((2, 15)); Hv[0, 3] = Hv[1, 4] = 1
    Hz = np.zeros((3, 15)); Hz[:, 3:6] = I3
    Hw = np.zeros((3, 15)); Hw[:, 12:15] = I3
    Rz = I3 * cfg.zupt_sigma ** 2

    Phi = np.eye(15)

    def add_node(t, Pm, d):
        nonlocal Phi
        out.node_t.append(t); out.node_Pm.append(Pm); out.node_Pp.append(f.P.copy())
        out.node_Phi.append(Phi); out.node_d.append(d)
        Phi = np.eye(15)

    def add_dense(t):
        out.dense.append((t, f.p.copy(), f.v.copy(), f.R.copy(), f.ba.copy(), f.bg.copy(),
                          len(out.node_t) - 1, np.diag(f.P)[:9].copy()))

    def gnss_update(k) -> np.ndarray:
        d = np.zeros(15)
        Rm = np.diag((g.sig_pos[k] * cfg.gnss_pos_scale) ** 2)
        dx, nis, S = f.update(g.pos[k] - f.p, Hp, Rm, gate=rej["p"] < cfg.max_consecutive_rejects)
        out.score += min(nis, CHI2_999[3]) + math.log(np.linalg.det(S))
        if dx is None:
            rej["p"] += 1; out.stats["gnss_pos_rej"] += 1
        else:
            rej["p"] = 0; out.stats["gnss_pos_ok"] += 1; d += dx
        if cfg.gnss_use_vel and g.has_vel[k]:
            dx, nis, S = f.update(g.vel[k] - f.v[:2], Hv, g.cov_vel[k], gate=rej["v"] < cfg.max_consecutive_rejects)
            out.score += min(nis, CHI2_999[2]) + math.log(np.linalg.det(S))
            if dx is None:
                rej["v"] += 1; out.stats["gnss_vel_rej"] += 1
            else:
                rej["v"] = 0; out.stats["gnss_vel_ok"] += 1; d += dx
        return d

    edges = imu.edges
    i0 = init.i0
    gi = int(np.searchsorted(g.t, edges[i0], side="right"))
    if store:
        add_node(edges[i0], f.P.copy(), np.zeros(15))
        add_dense(edges[i0])
    next_node = edges[i0] + 1.0 / cfg.node_rate
    last_zupt = -1e9
    zupt_dt = 1.0 / cfg.zupt_rate

    for i in range(i0, len(imu)):
        ta, tb = edges[i], edges[i + 1]
        if t_stop is not None and ta > t_stop:
            break
        dt = tb - ta
        tcur = ta
        dth, dv, dp = imu.dtheta[i], imu.dv[i], imu.dp[i]
        while gi < len(g.t) and g.t[gi] <= tb:
            tg = g.t[gi]
            if tg > tcur:   # Teilschritt bis zur Messzeit
                a = (tg - tcur) / dt
                Phi = f.predict(dth * a, dv * a, dp * a * a, tg - tcur) @ Phi
                tcur = tg
            Pm = f.P.copy()
            d = gnss_update(gi)
            if store:
                add_node(tg, Pm, d)
                add_dense(tg)
            gi += 1
        if tb > tcur:
            a = (tb - tcur) / dt
            Phi = f.predict(dth * a, dv * a, dp * a * a, tb - tcur) @ Phi
        Pm = f.P.copy()
        d = np.zeros(15)
        node = False
        if zupt_ok[i] and tb - last_zupt >= zupt_dt:
            dx, _, _ = f.update(-f.v, Hz, Rz, gate=False)
            d += dx
            Rw = I3 * (cfg.zaru_sigma ** 2 + cfg.gyro_noise ** 2 / dt)
            dx, _, _ = f.update(imu.gyro[i] - f.bg, Hw, Rw, gate=False)
            d += dx
            last_zupt = tb
            out.stats["zupt"] += 1
            node = True
        if tb >= next_node:
            node = True
            next_node += 1.0 / cfg.node_rate
        if store:
            if node:
                add_node(tb, Pm, d)
            add_dense(tb)
        if (i - i0) % 2000 == 0:   # Orthonormalität erhalten
            u, _, vt = np.linalg.svd(f.R)
            f.R = u @ vt
    return out


def _smooth(run: _Run):
    N = len(run.node_t)
    e = np.zeros((N, 15))
    Ps_diag = np.zeros((N, 15))
    Ps = run.node_Pp[-1]
    Ps_diag[-1] = np.diag(Ps)
    for k in range(N - 2, -1, -1):
        Pm1, Phi1, Ppk = run.node_Pm[k + 1], run.node_Phi[k + 1], run.node_Pp[k]
        C = np.linalg.solve(Pm1, Phi1 @ Ppk).T
        e[k] = C @ (e[k + 1] + run.node_d[k + 1])
        Ps = Ppk + C @ (Ps - Pm1) @ C.T
        Ps = 0.5 * (Ps + Ps.T)
        Ps_diag[k] = np.diag(Ps)
    return e, Ps_diag, np.array(run.node_t), np.array(run.node_d)


def _to_frame(t, p, v, R, ba, bg, sig, frame: LocalFrame, static=None) -> pd.DataFrame:
    lat, lon, alt = frame.to_lla(p)
    roll, pitch, yaw = euler_zyx(R)
    df = pd.DataFrame({
        "t": t, "E": p[:, 0], "N": p[:, 1], "U": p[:, 2], "lat": lat, "lon": lon, "alt": alt,
        "vE": v[:, 0], "vN": v[:, 1], "vU": v[:, 2],
        "speed_kmh": np.linalg.norm(v, axis=1) * 3.6,
        "roll_deg": np.degrees(roll), "pitch_deg": np.degrees(pitch), "yaw_deg": np.degrees(yaw),
        "sig_E": sig[:, 0], "sig_N": sig[:, 1], "sig_U": sig[:, 2],
        "ba_x": ba[:, 0], "ba_y": ba[:, 1], "ba_z": ba[:, 2],
        "bg_x": bg[:, 0], "bg_y": bg[:, 1], "bg_z": bg[:, 2],
    })
    if static is not None:
        df["static"] = static
    return df


def run_eskf(session, cfg: EskfConfig | None = None, frame: LocalFrame | None = None,
             verbose: bool = True) -> FusionResult:
    cfg = cfg or EskfConfig()
    if "fix" not in session:
        raise ValueError("Aufnahme enthält keine GNSS-Fixes")
    frame = frame or frame_from_fixes(session["fix"])
    gm = prepare_fixes(session["fix"], frame)
    imu = prepare_imu(session, cfg.imu_rate)
    static = detect_static(imu)
    zupt_ok = _zupt_allowed(imu, gm, static, cfg.zupt_max_gnss_speed)
    grav = normal_gravity(frame.lat0, frame.h0)
    init = initialize(imu, gm, static)

    # --- Yaw-Suche ---------------------------------------------------------
    moving = np.flatnonzero((gm.speed > 2.0) & (gm.t > imu.edges[init.i0]))
    scores = {}
    if len(moving):
        t_stop = gm.t[moving[0]] + cfg.yaw_window_after_motion_s
        for k in range(cfg.yaw_hypotheses):
            yaw = 2 * math.pi * k / cfg.yaw_hypotheses
            r = _run(imu, gm, zupt_ok, cfg, init, yaw, grav, store=False, t_stop=t_stop)
            scores[round(math.degrees(yaw))] = r.score
        yaw0 = math.radians(min(scores, key=scores.get))
    else:
        yaw0 = 0.0
        cfg = EskfConfig(**{**cfg.__dict__, "init_yaw_deg": 180.0})
    if verbose and scores:
        best = sorted(scores.items(), key=lambda kv: kv[1])[:3]
        print("Yaw-Suche (beste 3, Grad: Score):", ", ".join(f"{k}°: {v:.0f}" for k, v in best))

    # --- Vorwärtsfilter + Glättung ----------------------------------------
    run = _run(imu, gm, zupt_ok, cfg, init, yaw0, grav, store=True)
    e, Ps_diag, node_t, node_d = _smooth(run)

    t = np.array([d[0] for d in run.dense])
    p = np.array([d[1] for d in run.dense])
    v = np.array([d[2] for d in run.dense])
    R = np.array([d[3] for d in run.dense])
    ba = np.array([d[4] for d in run.dense])
    bg = np.array([d[5] for d in run.dense])
    kn = np.array([d[6] for d in run.dense])
    Pf = np.array([d[7] for d in run.dense])

    st_dense = np.interp(t, imu.edges[1:], static.astype(float)) > 0.5
    forward = _to_frame(t, p, v, R, ba, bg, np.sqrt(Pf[:, 0:3]), frame, st_dense)

    # Korrektur zwischen Knoten interpolieren: von e_k (rel. x_k⁺) nach e_{k+1}+d_{k+1} (rel. x_{k+1}⁻)
    N = len(node_t)
    nxt = np.vstack([e[1:] + node_d[1:], e[-1:]])
    nxt_P = np.vstack([Ps_diag[1:], Ps_diag[-1:]])
    t_next = np.append(node_t[1:], node_t[-1] + 1.0)
    alpha = np.clip((t - node_t[kn]) / np.maximum(t_next[kn] - node_t[kn], 1e-9), 0, 1)
    alpha[kn == N - 1] = 0
    corr = (1 - alpha)[:, None] * e[kn] + alpha[:, None] * nxt[kn]
    Pd = (1 - alpha)[:, None] * Ps_diag[kn] + alpha[:, None] * nxt_P[kn]
    p_s = p + corr[:, 0:3]
    v_s = v + corr[:, 3:6]
    R_s = R @ so3_exp_batch(corr[:, 6:9])
    smoothed = _to_frame(t, p_s, v_s, R_s, ba + corr[:, 9:12], bg + corr[:, 12:15],
                         np.sqrt(np.maximum(Pd[:, 0:3], 0)), frame, st_dense)

    # Körpertempo: Das Handy pendelt mit Arm/Schritt (±1 m/s). Den horizontalen Geschwindigkeits-
    # VEKTOR über 2 s mitteln, dann den Betrag nehmen (Betrag zuerst würde das Pendeln mitzählen).
    k = max(1, int(round(2.0 * imu.rate)))
    for df in (forward, smoothed):
        vE = df.vE.rolling(k, center=True, min_periods=1).mean().to_numpy()
        vN = df.vN.rolling(k, center=True, min_periods=1).mean().to_numpy()
        df["speed_body_kmh"] = 3.6 * np.hypot(vE, vN)

    stats = dict(run.stats)
    stats["nodes"] = N
    if verbose:
        print("Fusion:", ", ".join(f"{k}={v}" for k, v in stats.items()))
    return FusionResult(smoothed=smoothed, forward=forward, frame=frame, gnss=gm, imu=imu,
                        static=static, yaw0_deg=math.degrees(yaw0), yaw_scores=scores, stats=stats)
