#!/usr/bin/env python3
"""HydraBreak Vision — deteksi postur, mata, dan kehadiran lewat webcam.

Berjalan lokal & offline. Frame kamera hanya diproses di memori — TIDAK pernah
disimpan, ditampilkan (kecuali mode `preview`), atau dikirim ke mana pun.
Yang ditulis ke database HydraBreak hanyalah angka ringkasan:

  app_state       : vision_heartbeat, vision_present, vision_last_seen, vision_distance_cm,
                    vision_blink_rate, vision_posture, vision_mode, vision_status
  vision_minutes  : ringkasan per menit (kehadiran, kedipan, jarak, postur)
  events          : ('vision','detected', note='jenis|detail')  → dinotifikasi oleh daemon Bash
                    ('eye','completed', source='camera')          → jeda mata 20-20-20 otomatis

Perintah:
  run        jalankan pemantauan (dipakai service)
  calibrate  rekam postur "baik" sebagai acuan pribadi
  preview    jendela pratinjau dengan angka-angka deteksi (untuk demo/cek posisi kamera)
  selftest   uji logika deteksi dengan data sintetis (tanpa kamera)

Mode analisis:
  mediapipe  Face Mesh (iris, kelopak mata, orientasi kepala) + Pose (bahu) — akurat
  lite       OpenCV Haar cascade (wajah saja) — kehadiran, jarak, posisi kepala
"""

import argparse
import json
import math
import os
import re
import signal
import sqlite3
import statistics
import sys
import time
from collections import deque
from datetime import datetime

IRIS_DIAMETER_CM = 1.17      # diameter iris manusia relatif konstan (±11.7 mm)
FACE_WIDTH_CM = 14.5         # lebar wajah rata-rata (untuk mode lite)

# Indeks landmark MediaPipe Face Mesh
LEFT_EYE = (33, 160, 158, 133, 153, 144)     # p1..p6 untuk Eye Aspect Ratio
RIGHT_EYE = (362, 385, 387, 263, 373, 380)
LEFT_IRIS = (469, 471)                       # tepi horizontal iris
RIGHT_IRIS = (474, 476)
NOSE_TIP, FACE_LEFT, FACE_RIGHT, FOREHEAD, CHIN = 1, 234, 454, 10, 152
EYE_OUTER_L, EYE_OUTER_R = 33, 263


# ── Konfigurasi ───────────────────────────────────────────────────
def load_config(path):
    cfg = {}
    if path and os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                m = re.match(r'^\s*([A-Z][A-Z0-9_]*)="?(.*?)"?\s*$', line)
                if m:
                    cfg[m.group(1)] = m.group(2)
    return cfg


class Settings:
    def __init__(self, raw):
        self.raw = raw

    def num(self, key, default):
        try:
            return float(self.raw.get(key, default))
        except (TypeError, ValueError):
            return float(default)

    def flag(self, key, default="1"):
        return str(self.raw.get(key, default)).strip() == "1"

    @property
    def fps(self): return max(1.0, min(30.0, self.num("VISION_FPS", 8)))
    @property
    def camera(self): return int(self.num("VISION_CAMERA_INDEX", 0))
    @property
    def hfov(self): return self.num("VISION_HFOV_DEG", 70)
    @property
    def min_distance(self): return self.num("VISION_MIN_DISTANCE_CM", 45)
    @property
    def posture_sec(self): return self.num("VISION_POSTURE_SEC", 60)
    @property
    def min_blink(self): return self.num("VISION_MIN_BLINK_PER_MIN", 8)
    @property
    def eye_break_sec(self): return self.num("EYE_DURATION_SEC", 20)
    @property
    def blink(self): return self.flag("VISION_BLINK")
    @property
    def posture(self): return self.flag("VISION_POSTURE")
    @property
    def auto_eye(self): return self.flag("VISION_AUTO_EYE_BREAK")


# ── Rumus (fungsi murni, mudah diuji) ─────────────────────────────
def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def eye_aspect_ratio(p):
    """EAR = (|p2-p6| + |p3-p5|) / (2·|p1-p4|). Mata tertutup → mendekati 0."""
    horizontal = dist(p[0], p[3])
    if horizontal <= 0:
        return None
    return (dist(p[1], p[5]) + dist(p[2], p[4])) / (2.0 * horizontal)


def focal_px(frame_w, hfov_deg):
    return (frame_w / 2.0) / math.tan(math.radians(hfov_deg) / 2.0)


def distance_from_size(size_px, real_cm, frame_w, hfov_deg):
    """Model kamera lubang jarum: jarak = fokus × ukuran_asli / ukuran_di_gambar."""
    if not size_px or size_px <= 0:
        return None
    return focal_px(frame_w, hfov_deg) * real_cm / size_px


def angle_deg(a, b):
    return math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))


def evaluate_posture(m, calib, settings):
    """Kembalikan (status, [alasan]). status: 'baik' | 'kurang' | '?'"""
    reasons, known = [], False
    c = calib or {}
    d = m.get("distance_cm")
    if d:
        known = True
        base = c.get("distance_cm")
        if base and d < base * 0.8:
            reasons.append("badan condong ke layar")
        elif d < settings.min_distance:
            reasons.append("wajah terlalu dekat ke layar")
    nr = m.get("neck_ratio")
    if nr is not None:
        known = True
        base = c.get("neck_ratio")
        if base and nr < base * 0.82:
            reasons.append("kepala turun / badan membungkuk")
    st = m.get("shoulder_tilt")
    if st is not None:
        known = True
        if abs(st - c.get("shoulder_tilt", 0.0)) > 8:
            reasons.append("bahu miring")
    roll = m.get("roll")
    if roll is not None:
        known = True
        if abs(roll - c.get("roll", 0.0)) > 12:
            reasons.append("kepala miring")
    fy = m.get("face_cy")
    if fy is not None and c.get("face_cy") is not None and m.get("mode") == "lite":
        known = True
        if fy > c["face_cy"] + 0.08:
            reasons.append("badan merosot")
    if not known:
        return "?", []
    return ("kurang" if reasons else "baik"), reasons


# ── Penyimpanan (SQLite HydraBreak) ───────────────────────────────
class Store:
    def __init__(self, db_path):
        self.conn = sqlite3.connect(db_path, timeout=5, isolation_level=None)
        self.conn.execute("PRAGMA busy_timeout=5000")

    def state(self, **values):
        rows = [(k, None if v is None else str(v)) for k, v in values.items()]
        self.conn.executemany(
            "INSERT INTO app_state(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value",
            rows)

    def get(self, key, default=None):
        row = self.conn.execute("SELECT value FROM app_state WHERE key=?", (key,)).fetchone()
        return row[0] if row and row[0] is not None else default

    def alert(self, kind, value, detail=""):
        self.conn.execute(
            "INSERT INTO events(event_type,status,value,source,note) VALUES('vision','detected',?,'camera',?)",
            (int(value) if value is not None else None, f"{kind}|{detail}"))

    def eye_done(self, seconds, now):
        self.conn.execute(
            "INSERT INTO events(event_type,status,duration_sec,source,note) VALUES('eye','completed',?,'camera',?)",
            (int(seconds), "terdeteksi kamera: berpaling dari layar"))
        self.conn.execute(
            "INSERT INTO reminder_state(reminder,last_done_at,snooze_until) VALUES('eye',?,0) "
            "ON CONFLICT(reminder) DO UPDATE SET last_done_at=excluded.last_done_at, snooze_until=0",
            (int(now),))

    def minute(self, key, agg):
        self.conn.execute(
            """INSERT INTO vision_minutes(minute,samples,present_samples,blinks,distance_cm,
                                          posture_samples,bad_posture_samples,away_gaze_samples)
               VALUES(?,?,?,?,?,?,?,?)
               ON CONFLICT(minute) DO UPDATE SET
                 samples=samples+excluded.samples,
                 present_samples=present_samples+excluded.present_samples,
                 blinks=blinks+excluded.blinks,
                 distance_cm=COALESCE((distance_cm+excluded.distance_cm)/2, distance_cm, excluded.distance_cm),
                 posture_samples=posture_samples+excluded.posture_samples,
                 bad_posture_samples=bad_posture_samples+excluded.bad_posture_samples,
                 away_gaze_samples=away_gaze_samples+excluded.away_gaze_samples""",
            (key, agg["samples"], agg["present"], agg["blinks"], agg["distance"],
             agg["posture"], agg["bad"], agg["away"]))


class NullStore(Store):
    """Untuk selftest: merekam panggilan tanpa database."""
    def __init__(self):
        self.alerts, self.eye, self.minutes, self.states = [], [], [], {}

    def state(self, **values): self.states.update(values)
    def get(self, key, default=None): return self.states.get(key, default)
    def alert(self, kind, value, detail=""): self.alerts.append((kind, value, detail))
    def eye_done(self, seconds, now): self.eye.append(seconds)
    def minute(self, key, agg): self.minutes.append((key, dict(agg)))


# ── Mesin status: dari metrik per frame → kedipan, peringatan, statistik ─
class Monitor:
    def __init__(self, settings, calib, store, mode):
        self.s, self.calib, self.store, self.mode = settings, calib or {}, store, mode
        self.last_seen = 0.0
        self.eye_closed_since = None
        self.blinks = deque()            # waktu kedipan
        self.presence = deque()          # (t, hadir?) untuk rasio kehadiran
        self.distance = None             # EMA
        self.away_since = None
        self.eye_logged = False
        self.last_eye_done = 0.0
        self.bad_since = None
        self.posture_alerted = False
        self.good_since = None
        self.close_since = None
        self.close_alerted = False
        self.last_blink_alert = float("-inf")
        self.last_blink_check = 0.0
        self.posture_status, self.posture_reasons = "?", []
        self.minute_key, self.agg = None, None
        self.last_state = 0.0
        ear_open = self.calib.get("ear_open")
        self.blink_thr = ear_open * 0.72 if ear_open else 0.21
        self.started = None

    def _new_agg(self):
        return {"samples": 0, "present": 0, "blinks": 0, "distance": None, "dist_n": 0,
                "posture": 0, "bad": 0, "away": 0}

    def _flush_minute(self, key):
        if self.minute_key and self.agg and self.agg["samples"] > 0:
            self.store.minute(self.minute_key, self.agg)
        self.minute_key, self.agg = key, self._new_agg()

    def blink_rate(self, now, window=60.0):
        while self.blinks and now - self.blinks[0] > 300:
            self.blinks.popleft()
        n = sum(1 for t in self.blinks if now - t <= window)
        span = min(window, now - self.started) if self.started else window
        return n * 60.0 / span if span >= 20 else None

    def update(self, m, now, wall=None):
        """m: dict metrik satu frame. now: detik monoton. wall: epoch untuk database."""
        wall = wall if wall is not None else time.time()
        if self.started is None:
            self.started = now
        key = datetime.fromtimestamp(wall).strftime("%Y-%m-%d %H:%M")
        if key != self.minute_key:
            self._flush_minute(key)
        a = self.agg
        a["samples"] += 1
        present = bool(m.get("present"))
        self.presence.append((now, present))
        while self.presence and now - self.presence[0][0] > 180:
            self.presence.popleft()

        if present:
            self.last_seen = wall
            a["present"] += 1
            # Kedipan: EAR turun di bawah ambang lalu naik lagi dalam < 0.6 dtk
            ear = m.get("ear")
            if self.s.blink and ear is not None:
                if ear < self.blink_thr:
                    if self.eye_closed_since is None:
                        self.eye_closed_since = now
                elif self.eye_closed_since is not None:
                    if now - self.eye_closed_since < 0.6:
                        self.blinks.append(now)
                        a["blinks"] += 1
                    self.eye_closed_since = None
            # Jarak (diperhalus EMA)
            d = m.get("distance_cm")
            if d:
                self.distance = d if self.distance is None else self.distance * 0.8 + d * 0.2
                a["distance"] = self.distance if a["distance"] is None else (a["distance"] * a["dist_n"] + self.distance) / (a["dist_n"] + 1)
                a["dist_n"] += 1
        else:
            self.eye_closed_since = None

        # Berpaling dari layar (wajah tidak ada / kepala menoleh jauh) → jeda mata otomatis
        away = (not present) or bool(m.get("looking_away"))
        if away:
            a["away"] += 1
            if self.away_since is None:
                self.away_since, self.eye_logged = now, False
            dur = now - self.away_since
            if (self.s.auto_eye and not self.eye_logged and dur >= self.s.eye_break_sec
                    and wall - self.last_eye_done > 300):
                self.store.eye_done(dur, wall)
                self.eye_logged, self.last_eye_done = True, wall
        else:
            self.away_since = None

        # Postur
        if present and self.s.posture:
            self.posture_status, self.posture_reasons = evaluate_posture(
                dict(m, distance_cm=self.distance, mode=self.mode), self.calib, self.s)
            if self.posture_status != "?":
                a["posture"] += 1
            if self.posture_status == "kurang":
                a["bad"] += 1
                self.good_since = None
                if self.bad_since is None:
                    self.bad_since = now
                if not self.posture_alerted and now - self.bad_since >= self.s.posture_sec:
                    self.store.alert("vision_posture", round(now - self.bad_since), ", ".join(self.posture_reasons))
                    self.posture_alerted = True
            elif self.posture_status == "baik":
                self.bad_since = None
                if self.good_since is None:
                    self.good_since = now
                if now - self.good_since >= 30:
                    self.posture_alerted = False      # siap memberi peringatan lagi

        # Terlalu dekat (≥ 30 dtk berturut-turut)
        if present and self.distance and self.distance < self.s.min_distance:
            if self.close_since is None:
                self.close_since = now
            if not self.close_alerted and now - self.close_since >= 30:
                self.store.alert("vision_too_close", round(self.distance), "")
                self.close_alerted = True
        elif present and self.distance and self.distance > self.s.min_distance + 5:
            self.close_since, self.close_alerted = None, False

        # Jarang berkedip: dicek tiap 60 dtk, jendela 3 menit, hanya bila hadir ≥ 80%
        if self.s.blink and now - self.last_blink_check >= 60:
            self.last_blink_check = now
            rate = self.blink_rate(now, 180)
            pres = sum(1 for _, p in self.presence if p) / max(1, len(self.presence))
            if (rate is not None and now - self.started >= 180 and pres >= 0.8
                    and rate < self.s.min_blink and now - self.last_blink_alert >= 600):
                self.store.alert("vision_blink", round(rate), "")
                self.last_blink_alert = now

        # Status untuk TUI/daemon (tiap ±2 dtk)
        if now - self.last_state >= 2:
            self.last_state = now
            rate = self.blink_rate(now)
            self.store.state(
                vision_heartbeat=int(wall), vision_present=int(present), vision_last_seen=int(self.last_seen),
                vision_distance_cm=round(self.distance) if self.distance else "",
                vision_blink_rate=round(rate) if rate is not None else "",
                vision_posture=self.posture_status, vision_posture_detail=", ".join(self.posture_reasons),
                vision_mode=self.mode, vision_status="aktif")

    def close(self):
        self._flush_minute(None)


# ── Analisis frame ────────────────────────────────────────────────
class MediapipeAnalyzer:
    mode = "mediapipe"

    def __init__(self, settings):
        import mediapipe as mp  # noqa: impor tertunda agar selftest tidak butuh mediapipe
        self.s = settings
        self.mesh = mp.solutions.face_mesh.FaceMesh(
            max_num_faces=1, refine_landmarks=True, min_detection_confidence=0.5, min_tracking_confidence=0.5)
        self.pose = mp.solutions.pose.Pose(model_complexity=0, min_detection_confidence=0.5) if settings.posture else None
        self.last_pose = 0.0
        self.pose_cache = {}

    def analyze(self, frame, now):
        import cv2
        h, w = frame.shape[:2]
        rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
        out = {"present": False}
        res = self.mesh.process(rgb)
        if res.multi_face_landmarks:
            lm = res.multi_face_landmarks[0].landmark
            px = lambda i: (lm[i].x * w, lm[i].y * h)  # noqa: E731
            ears = [eye_aspect_ratio([px(i) for i in LEFT_EYE]), eye_aspect_ratio([px(i) for i in RIGHT_EYE])]
            ears = [e for e in ears if e is not None]
            iris = statistics.mean([dist(px(LEFT_IRIS[0]), px(LEFT_IRIS[1])), dist(px(RIGHT_IRIS[0]), px(RIGHT_IRIS[1]))])
            left, right, nose = px(FACE_LEFT), px(FACE_RIGHT), px(NOSE_TIP)
            top, chin = px(FOREHEAD), px(CHIN)
            fw = right[0] - left[0]
            fh = chin[1] - top[1]
            yaw = (nose[0] - left[0]) / fw - 0.5 if fw > 0 else 0.0           # -0.5..0.5, 0 = menghadap layar
            pitch = (nose[1] - top[1]) / fh - 0.5 if fh > 0 else 0.0
            out.update(
                present=True, ear=statistics.mean(ears) if ears else None, iris_px=iris,
                distance_cm=distance_from_size(iris, IRIS_DIAMETER_CM, w, self.s.hfov),
                yaw=yaw, pitch=pitch, roll=angle_deg(px(EYE_OUTER_L), px(EYE_OUTER_R)),
                looking_away=abs(yaw) > 0.2 or abs(pitch - 0.05) > 0.22,
                face_cy=(top[1] + chin[1]) / 2 / h)
        # Pose (bahu) cukup 1x per detik
        if self.pose and now - self.last_pose >= 1.0:
            self.last_pose = now
            self.pose_cache = {}
            pr = self.pose.process(rgb)
            if pr.pose_landmarks:
                pl = pr.pose_landmarks.landmark
                ls, rs, nz = pl[11], pl[12], pl[0]
                if ls.visibility > 0.5 and rs.visibility > 0.5:
                    sw = math.hypot((ls.x - rs.x) * w, (ls.y - rs.y) * h)
                    mid_y = (ls.y + rs.y) / 2 * h
                    if sw > 0:
                        self.pose_cache = {
                            "neck_ratio": (mid_y - nz.y * h) / sw,
                            "shoulder_tilt": angle_deg((rs.x * w, rs.y * h), (ls.x * w, ls.y * h)),
                        }
        if out["present"]:
            out.update(self.pose_cache)
        return out


class LiteAnalyzer:
    mode = "lite"

    def __init__(self, settings):
        import cv2
        self.s = settings
        if not hasattr(cv2, "CascadeClassifier"):
            raise RuntimeError("OpenCV ini tidak punya Haar cascade (OpenCV 5?). Jalankan ulang: hydrabreak vision setup --lite")
        self.face = cv2.CascadeClassifier(os.path.join(cv2.data.haarcascades, "haarcascade_frontalface_default.xml"))

    def analyze(self, frame, now):
        import cv2
        h, w = frame.shape[:2]
        gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
        faces = self.face.detectMultiScale(gray, scaleFactor=1.15, minNeighbors=5, minSize=(60, 60))
        if len(faces) == 0:
            return {"present": False}
        x, y, fw, fh = max(faces, key=lambda f: f[2] * f[3])
        return {"present": True, "face_w": fw, "face_cy": (y + fh / 2) / h,
                "distance_cm": distance_from_size(fw, FACE_WIDTH_CM, w, self.s.hfov)}


def make_analyzer(settings, force_lite=False):
    if not force_lite:
        try:
            return MediapipeAnalyzer(settings)
        except Exception as exc:  # mediapipe tidak terpasang / tidak didukung
            print(f"[vision] MediaPipe tidak tersedia ({exc}); memakai mode lite (OpenCV).", file=sys.stderr)
    return LiteAnalyzer(settings)


class LoopingSource:
    """Gambar/video sebagai pengganti kamera (pengujian & demo). Diputar berulang."""
    def __init__(self, path):
        import cv2
        self.path, self.cv2 = path, cv2
        self.image = cv2.imread(path)
        self.cap = None if self.image is not None else cv2.VideoCapture(path)

    def isOpened(self):
        return self.image is not None or (self.cap is not None and self.cap.isOpened())

    def read(self):
        if self.image is not None:
            return True, self.image.copy()
        ok, frame = self.cap.read()
        if not ok:
            self.cap.release()
            self.cap = self.cv2.VideoCapture(self.path)
            ok, frame = self.cap.read()
        return ok, frame

    def set(self, *_):
        pass

    def release(self):
        if self.cap is not None:
            self.cap.release()


def open_camera(index, source=None):
    import cv2
    if source:
        src = LoopingSource(source)
        return src if src.isOpened() else None
    backend = cv2.CAP_DSHOW if os.name == "nt" else cv2.CAP_ANY
    cap = cv2.VideoCapture(index, backend)
    if not cap or not cap.isOpened():
        return None
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
    return cap


def log(msg):
    print(f"[{datetime.now():%Y-%m-%d %H:%M:%S}] {msg}", flush=True)


# ── Perintah ──────────────────────────────────────────────────────
def cmd_run(args):
    settings = Settings(load_config(args.config))
    calib = json.load(open(args.calib)) if args.calib and os.path.exists(args.calib) else {}
    store = Store(args.db)
    analyzer = make_analyzer(settings, args.lite)
    monitor = Monitor(settings, calib, store, analyzer.mode)
    stop = {"flag": False}
    signal.signal(signal.SIGTERM, lambda *_: stop.update(flag=True))
    signal.signal(signal.SIGINT, lambda *_: stop.update(flag=True))
    log(f"Kamera HydraBreak berjalan (mode {analyzer.mode}, {settings.fps:g} fps, kalibrasi: {'ya' if calib else 'belum'})")
    cap, last_cfg, cam_retry = None, 0.0, 0.0
    try:
        t_start = time.monotonic()
        while not stop["flag"]:
            t0 = time.monotonic()
            if args.seconds and t0 - t_start >= args.seconds:
                break
            if t0 - last_cfg >= 30:          # baca ulang config secara berkala
                settings.raw = load_config(args.config)
                last_cfg = t0
            if not settings.flag("VISION_ENABLED", "0") and not args.force:
                store.state(vision_status="nonaktif")
                log("VISION_ENABLED=0 — berhenti.")
                break
            paused_until = int(float(store.get("vision_paused_until", 0) or 0))
            meeting = store.get("vision_meeting", "0") == "1"
            if paused_until > time.time() or meeting:
                if cap is not None:
                    cap.release(); cap = None
                    log("Kamera dilepas (" + ("aplikasi rapat terbuka" if meeting else "dijeda") + ")")
                store.state(vision_status="rapat" if meeting else "dijeda", vision_heartbeat=int(time.time()))
                time.sleep(5)
                continue
            if cap is None:
                if t0 < cam_retry:
                    time.sleep(1)
                    continue
                cap = open_camera(settings.camera, args.source)
                if cap is None:
                    store.state(vision_status="kamera tidak tersedia", vision_heartbeat=int(time.time()))
                    log("Kamera tidak bisa dibuka (dipakai aplikasi lain / izin ditolak). Coba lagi 30 dtk.")
                    cam_retry = t0 + 30
                    continue
            ok, frame = cap.read()
            if not ok:
                cap.release(); cap = None; cam_retry = t0 + 5
                continue
            metrics = analyzer.analyze(frame, t0)
            del frame                         # frame tidak disimpan
            monitor.update(metrics, t0)
            time.sleep(max(0.0, 1.0 / settings.fps - (time.monotonic() - t0)))
    finally:
        if cap is not None:
            cap.release()
        monitor.close()
        store.state(vision_status="berhenti", vision_present="")
        log("Kamera HydraBreak berhenti.")


def collect(analyzer, cap, seconds, preview=False, label=""):
    import cv2
    samples, end = [], time.monotonic() + seconds
    while time.monotonic() < end:
        ok, frame = cap.read()
        if not ok:
            continue
        m = analyzer.analyze(frame, time.monotonic())
        if m.get("present"):
            samples.append(m)
        time.sleep(1 / 15)                     # cukup ±15 fps, hemat CPU
        if preview:
            cv2.putText(frame, f"{label} {end - time.monotonic():.0f}s", (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.8, (0, 200, 255), 2)
            cv2.imshow("HydraBreak - kalibrasi", frame)
            cv2.waitKey(1)
    return samples


def median_of(samples, key):
    vals = [s[key] for s in samples if s.get(key) is not None]
    return statistics.median(vals) if vals else None


def cmd_calibrate(args):
    settings = Settings(load_config(args.config))
    analyzer = make_analyzer(settings, args.lite)
    cap = open_camera(settings.camera, args.source)
    if cap is None:
        sys.exit("Kamera tidak bisa dibuka. Tutup aplikasi lain yang memakai kamera, atau beri izin kamera ke Terminal.")
    print("Kalibrasi postur HydraBreak")
    print("  1. Duduk TEGAK dengan nyaman, punggung bersandar, bahu rileks.")
    print("  2. Atur jarak ke layar ±50–70 cm (sepanjang lengan).")
    print("  3. Lihat ke tengah layar dan berkedip seperti biasa.")
    for i in range(3, 0, -1):
        print(f"  Mulai dalam {i}…", flush=True)
        time.sleep(1)
    print("  Merekam 6 detik…", flush=True)
    samples = collect(analyzer, cap, 6, args.preview, "Duduk tegak")
    cap.release()
    if args.preview:
        import cv2
        cv2.destroyAllWindows()
    if len(samples) < 5:
        sys.exit("Wajah tidak terdeteksi cukup lama. Pastikan cahaya cukup dan wajah terlihat kamera, lalu ulangi.")
    ears = sorted(s["ear"] for s in samples if s.get("ear") is not None)
    calib = {
        "mode": analyzer.mode,
        "created": datetime.now().isoformat(timespec="seconds"),
        "distance_cm": median_of(samples, "distance_cm"),
        "neck_ratio": median_of(samples, "neck_ratio"),
        "shoulder_tilt": median_of(samples, "shoulder_tilt") or 0.0,
        "roll": median_of(samples, "roll") or 0.0,
        "face_cy": median_of(samples, "face_cy"),
        # EAR "mata terbuka" = persentil 75 (kedipan diabaikan)
        "ear_open": ears[int(len(ears) * 0.75)] if ears else None,
        "samples": len(samples),
    }
    if args.distance:
        # Pengguna mengukur jarak sungguhan → koreksi sudut pandang kamera
        calib["distance_cm"] = args.distance
    os.makedirs(os.path.dirname(args.calib), exist_ok=True)
    with open(args.calib, "w", encoding="utf-8") as fh:
        json.dump(calib, fh, indent=2)
    print("\nKalibrasi tersimpan:", args.calib)
    print(f"  mode            : {calib['mode']}")
    print(f"  jarak ke layar  : ±{calib['distance_cm']:.0f} cm" if calib["distance_cm"] else "  jarak ke layar  : ?")
    print(f"  bahu terdeteksi : {'ya' if calib['neck_ratio'] else 'tidak (bahu di luar frame — postur dinilai dari kepala & jarak)'}")
    print(f"  EAR mata terbuka: {calib['ear_open']:.3f}" if calib["ear_open"] else "  EAR mata terbuka: ? (mode lite tidak mendeteksi kedipan)")


def cmd_preview(args):
    import cv2
    settings = Settings(load_config(args.config))
    calib = json.load(open(args.calib)) if args.calib and os.path.exists(args.calib) else {}
    analyzer = make_analyzer(settings, args.lite)
    monitor = Monitor(settings, calib, NullStore(), analyzer.mode)
    cap = open_camera(settings.camera, args.source)
    if cap is None:
        sys.exit("Kamera tidak bisa dibuka.")
    print("Pratinjau kamera — tekan q di jendela untuk keluar. Tidak ada yang direkam.")
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        now = time.monotonic()
        m = analyzer.analyze(frame, now)
        monitor.update(m, now)
        rate = monitor.blink_rate(now)
        lines = [
            f"mode: {analyzer.mode}   hadir: {'ya' if m.get('present') else 'tidak'}",
            f"jarak: {monitor.distance:.0f} cm" if monitor.distance else "jarak: ?",
            f"kedip: {len(monitor.blinks)} total, {rate:.0f}/menit" if rate is not None else f"kedip: {len(monitor.blinks)} total",
            f"postur: {monitor.posture_status} {', '.join(monitor.posture_reasons)}",
            f"menoleh: {'ya' if m.get('looking_away') else 'tidak'}   EAR: {m['ear']:.2f}" if m.get("ear") else "",
        ]
        for i, text in enumerate(l for l in lines if l):
            cv2.putText(frame, text, (10, 25 + i * 24), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 0, 0), 4)
            cv2.putText(frame, text, (10, 25 + i * 24), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (80, 255, 120), 1)
        cv2.imshow("HydraBreak - pratinjau kamera", frame)
        if cv2.waitKey(1) & 0xFF in (ord("q"), 27):
            break
    cap.release()
    cv2.destroyAllWindows()


def cmd_selftest(_args):
    """Uji logika tanpa kamera: kedipan, jarak, postur, jeda mata, jarang berkedip."""
    s = Settings({"VISION_MIN_DISTANCE_CM": "45", "VISION_POSTURE_SEC": "60", "EYE_DURATION_SEC": "20",
                  "VISION_MIN_BLINK_PER_MIN": "8"})
    ok = True

    def check(name, cond):
        nonlocal ok
        print(("  ✔ " if cond else "  ✘ ") + name)
        ok = ok and cond

    # Rumus
    check("rumus EAR benar (contoh = 0.6)", abs(eye_aspect_ratio([(0, 0), (1, -1.5), (2, -1.5), (5, 0), (2, 1.5), (1, 1.5)]) - 0.6) < 1e-9)
    d = distance_from_size(focal_px(640, 70) * IRIS_DIAMETER_CM / 60, IRIS_DIAMETER_CM, 640, 70)
    check("jarak dari ukuran iris konsisten (60 cm)", abs(d - 60) < 1e-6)
    st, why = evaluate_posture({"distance_cm": 40}, {}, s)
    check("postur: terlalu dekat → kurang", st == "kurang" and why)
    st, _ = evaluate_posture({"neck_ratio": 0.5, "distance_cm": 60}, {"neck_ratio": 0.7, "distance_cm": 60}, s)
    check("postur: kepala turun 29% dari kalibrasi → kurang", st == "kurang")
    st, _ = evaluate_posture({"neck_ratio": 0.68, "distance_cm": 58, "roll": 2}, {"neck_ratio": 0.7, "distance_cm": 60}, s)
    check("postur: mendekati kalibrasi → baik", st == "baik")

    # Simulasi 5 menit @ 10 fps
    store = NullStore()
    mon = Monitor(s, {"ear_open": 0.30, "distance_cm": 60, "neck_ratio": 0.7}, store, "mediapipe")
    t, wall0 = 0.0, 1_800_000_000.0
    # 0–120 dtk: normal, berkedip 15x/menit
    while t < 120:
        blink = (t % 4.0) < 0.15
        mon.update({"present": True, "ear": 0.12 if blink else 0.30, "distance_cm": 60, "neck_ratio": 0.7}, t, wall0 + t)
        t += 0.1
    check("kedipan terhitung ±30 dalam 2 menit", 26 <= len(mon.blinks) <= 32)
    # 120–150 dtk: menoleh/pergi 30 dtk → jeda mata otomatis
    while t < 150:
        mon.update({"present": False}, t, wall0 + t)
        t += 0.1
    check("jeda mata otomatis tercatat", len(store.eye) == 1 and store.eye[0] >= 20)
    # 150–240 dtk: membungkuk 90 dtk → satu peringatan postur
    while t < 240:
        mon.update({"present": True, "ear": 0.30, "distance_cm": 60, "neck_ratio": 0.45}, t, wall0 + t)
        t += 0.1
    kinds = [a[0] for a in store.alerts]
    check("peringatan postur sekali", kinds.count("vision_posture") == 1)
    # 240–420 dtk: terlalu dekat & tidak berkedip
    while t < 420:
        mon.update({"present": True, "ear": 0.30, "distance_cm": 35, "neck_ratio": 0.7}, t, wall0 + t)
        t += 0.1
    kinds = [a[0] for a in store.alerts]
    check("peringatan terlalu dekat", "vision_too_close" in kinds)
    check("peringatan jarang berkedip", "vision_blink" in kinds)
    mon.close()
    check("ringkasan per menit ditulis", len(store.minutes) >= 6)
    check("status heartbeat ditulis", "vision_heartbeat" in store.states)
    print("Selftest:", "LULUS" if ok else "GAGAL")
    sys.exit(0 if ok else 1)


def main():
    p = argparse.ArgumentParser(description="HydraBreak Vision")
    p.add_argument("command", choices=["run", "calibrate", "preview", "selftest"])
    p.add_argument("--db")
    p.add_argument("--config")
    p.add_argument("--calib")
    p.add_argument("--lite", action="store_true", help="paksa mode OpenCV (tanpa MediaPipe)")
    p.add_argument("--preview", action="store_true", help="tampilkan jendela saat kalibrasi")
    p.add_argument("--distance", type=float, help="jarak sebenarnya ke layar saat kalibrasi (cm)")
    p.add_argument("--force", action="store_true", help="jalan walau VISION_ENABLED=0")
    p.add_argument("--source", help="file gambar/video pengganti kamera (uji & demo)")
    p.add_argument("--seconds", type=float, default=0, help="run: berhenti otomatis setelah N detik")
    args = p.parse_args()
    if args.command in ("run",) and not args.db:
        p.error("--db wajib untuk run")
    {"run": cmd_run, "calibrate": cmd_calibrate, "preview": cmd_preview, "selftest": cmd_selftest}[args.command](args)


if __name__ == "__main__":
    main()
