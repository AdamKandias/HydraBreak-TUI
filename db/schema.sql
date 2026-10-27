-- HydraBreak — skema database SQLite
-- Lokasi default: ~/.local/share/hydrabreak/hydrabreak.sqlite3
-- Semua waktu teks disimpan dalam waktu lokal (format 'YYYY-MM-DD HH:MM:SS').

PRAGMA foreign_keys = ON;

-- Log seluruh aktivitas (event log). Satu baris = satu kejadian.
--   event_type : water | eye | move | stretch | posture | break | focus
--                | longwork | mood | idle_break
--   status     : completed | skipped | snoozed | notified | interrupted
--   source     : cli | tui | telegram | notify | daemon | auto | demo
CREATE TABLE IF NOT EXISTS events (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    event_type   TEXT    NOT NULL,
    status       TEXT    NOT NULL DEFAULT 'completed',
    amount_ml    INTEGER,
    duration_sec INTEGER,
    value        INTEGER,
    source       TEXT    NOT NULL DEFAULT 'cli',
    note         TEXT,
    created_at   TEXT    NOT NULL DEFAULT (datetime('now','localtime'))
);
CREATE INDEX IF NOT EXISTS idx_events_created ON events(created_at);
CREATE INDEX IF NOT EXISTS idx_events_type    ON events(event_type, created_at);

-- Sesi kerja (manual lewat `work start/stop` atau otomatis oleh daemon).
CREATE TABLE IF NOT EXISTS work_sessions (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    started_at  TEXT    NOT NULL DEFAULT (datetime('now','localtime')),
    ended_at    TEXT,
    active_sec  INTEGER NOT NULL DEFAULT 0,   -- estimasi waktu aktif (input terdeteksi)
    source      TEXT    NOT NULL DEFAULT 'cli',
    note        TEXT
);
CREATE INDEX IF NOT EXISTS idx_sessions_started ON work_sessions(started_at);

-- Status tiap jenis pengingat (epoch detik).
CREATE TABLE IF NOT EXISTS reminder_state (
    reminder          TEXT PRIMARY KEY,
    last_notified_at  INTEGER NOT NULL DEFAULT 0,
    last_done_at      INTEGER NOT NULL DEFAULT 0,
    snooze_until      INTEGER NOT NULL DEFAULT 0
);

-- Key-value untuk state aplikasi: offset Telegram, laporan terkirim,
-- sesi fokus berjalan, heartbeat daemon, mode jangan ganggu, dll.
CREATE TABLE IF NOT EXISTS app_state (
    key   TEXT PRIMARY KEY,
    value TEXT
);

-- Ringkasan event per hari.
CREATE VIEW IF NOT EXISTS v_event_daily AS
SELECT
    date(created_at) AS day,
    SUM(CASE WHEN event_type='water' AND status='completed' THEN COALESCE(amount_ml,0) ELSE 0 END) AS water_ml,
    SUM(event_type='water'   AND status='completed') AS water_count,
    SUM(event_type='water'   AND status='notified')  AS water_reminders,
    SUM(event_type='eye'     AND status='completed') AS eye_done,
    SUM(event_type='eye'     AND status='notified')  AS eye_reminders,
    SUM(event_type='move'    AND status='completed') AS move_done,
    SUM(event_type='move'    AND status='notified')  AS move_reminders,
    SUM(event_type='stretch' AND status='completed') AS stretch_done,
    SUM(event_type='stretch' AND status='notified')  AS stretch_reminders,
    SUM(event_type='posture' AND status='completed') AS posture_done,
    SUM(event_type='posture' AND status='notified')  AS posture_reminders,
    SUM(event_type='break'   AND status='completed') AS break_done,
    SUM(event_type='idle_break')                     AS idle_breaks,
    SUM(event_type='focus'   AND status='completed') AS focus_done,
    SUM(event_type='focus'   AND status='interrupted') AS focus_interrupted,
    SUM(CASE WHEN event_type='focus' AND status IN ('completed','interrupted') THEN COALESCE(duration_sec,0) ELSE 0 END) AS focus_sec,
    SUM(status='skipped') AS skipped,
    SUM(status='snoozed') AS snoozed,
    ROUND(AVG(CASE WHEN event_type='mood' THEN value END), 1) AS energy_avg
FROM events
GROUP BY date(created_at);

-- Ringkasan sesi kerja per hari (sesi dihitung pada tanggal mulainya).
CREATE VIEW IF NOT EXISTS v_work_daily AS
SELECT
    date(started_at) AS day,
    COUNT(*)         AS sessions,
    SUM(MAX(0, strftime('%s', COALESCE(ended_at, datetime('now','localtime'))) - strftime('%s', started_at))) AS work_sec,
    SUM(active_sec)  AS active_sec
FROM work_sessions
GROUP BY date(started_at);

-- ── v2: log aplikasi ─────────────────────────────────────────────
-- Rentang waktu sebuah aplikasi berada di depan (foreground) tanpa jeda idle.
CREATE TABLE IF NOT EXISTS app_usage (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    app          TEXT    NOT NULL,
    title        TEXT,
    started_at   TEXT    NOT NULL,
    ended_at     TEXT    NOT NULL,
    duration_sec INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_app_usage_started ON app_usage(started_at);
CREATE INDEX IF NOT EXISTS idx_app_usage_app     ON app_usage(app, started_at);

-- Aplikasi dibuka / ditutup (perubahan daftar jendela aplikasi yang terbuka)
CREATE TABLE IF NOT EXISTS app_events (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    app        TEXT NOT NULL,
    event      TEXT NOT NULL,              -- open | close
    created_at TEXT NOT NULL DEFAULT (datetime('now','localtime'))
);
CREATE INDEX IF NOT EXISTS idx_app_events_created ON app_events(created_at);

CREATE VIEW IF NOT EXISTS v_app_daily AS
SELECT date(started_at) AS day, app,
       SUM(duration_sec) AS focus_sec,
       COUNT(*)          AS focus_count
FROM app_usage
GROUP BY date(started_at), app;

-- ── v2: kamera (computer vision) ─────────────────────────────────
-- Ringkasan per menit dari modul kamera. Tidak ada gambar yang disimpan.
CREATE TABLE IF NOT EXISTS vision_minutes (
    minute               TEXT PRIMARY KEY,  -- 'YYYY-MM-DD HH:MM'
    samples              INTEGER NOT NULL DEFAULT 0,
    present_samples      INTEGER NOT NULL DEFAULT 0,
    blinks               INTEGER NOT NULL DEFAULT 0,
    distance_cm          REAL,
    posture_samples      INTEGER NOT NULL DEFAULT 0,
    bad_posture_samples  INTEGER NOT NULL DEFAULT 0,
    away_gaze_samples    INTEGER NOT NULL DEFAULT 0
);

CREATE VIEW IF NOT EXISTS v_vision_daily AS
SELECT substr(minute, 1, 10) AS day,
       SUM(present_samples) * 1.0 / NULLIF(SUM(samples), 0)            AS present_ratio,
       SUM(CASE WHEN present_samples > 0 THEN 1 ELSE 0 END)            AS present_min,
       SUM(blinks)                                                     AS blinks,
       ROUND(AVG(distance_cm), 1)                                      AS distance_cm,
       SUM(bad_posture_samples) * 1.0 / NULLIF(SUM(posture_samples), 0) AS bad_posture_ratio
FROM vision_minutes
GROUP BY substr(minute, 1, 10);

-- ── v3: log perangkat ────────────────────────────────────────────
-- Nyala/mati, tidur/bangun, kunci layar, idle↔aktif, USB, jaringan, baterai (lihat lib/device.sh)
CREATE TABLE IF NOT EXISTS device_events (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    kind       TEXT NOT NULL,              -- power | screen | presence | usb | network | battery
    event      TEXT NOT NULL,
    detail     TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now','localtime'))
);
CREATE INDEX IF NOT EXISTS idx_device_events_created ON device_events(created_at);

PRAGMA user_version = 3;
