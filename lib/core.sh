# shellcheck shell=bash
# HydraBreak — core: path, konfigurasi, utilitas umum, dan akses SQLite.
# Kompatibel dengan bash >= 3.2 (tanpa associative array / mapfile).

HB_VERSION="2.0.0"

# ── Path ──────────────────────────────────────────────────────────
if [[ -n ${HYDRABREAK_HOME:-} ]]; then
    HB_CONFIG_DIR="$HYDRABREAK_HOME/config"
    HB_DATA_DIR="$HYDRABREAK_HOME/data"
else
    HB_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hydrabreak"
    HB_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/hydrabreak"
fi
HB_CONFIG_FILE="$HB_CONFIG_DIR/config"
HB_DB="$HB_DATA_DIR/hydrabreak.sqlite3"
HB_RUN_DIR="$HB_DATA_DIR/run"
HB_SCHEMA="$HB_ROOT/db/schema.sql"
HB_SCHEMA_VERSION=3
HB_SOURCE="${HB_SOURCE:-cli}"

# ── Warna (dimatikan bila bukan terminal atau NO_COLOR diset) ─────
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
    C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[38;5;45m'; C_MAGENTA=$'\033[38;5;213m'; C_CYAN=$'\033[38;5;51m'
    C_ORANGE=$'\033[38;5;214m'; C_LIME=$'\033[38;5;118m'; C_WHITE=$'\033[38;5;255m'
    BG_CYAN=$'\033[48;5;30m'; BG_MAGENTA=$'\033[48;5;90m'; BG_RED=$'\033[48;5;124m'
else
    C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""
    C_BLUE=""; C_MAGENTA=""; C_CYAN=""; C_ORANGE=""; C_LIME=""; C_WHITE=""
    BG_CYAN=""; BG_MAGENTA=""; BG_RED=""
fi

hb_log()  { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
hb_info() { printf '%s\n' "${C_CYAN}›${C_RESET} $*"; }
hb_ok()   { printf '%s\n' "${C_GREEN}✔${C_RESET} $*"; }
hb_warn() { printf '%s\n' "${C_YELLOW}!${C_RESET} $*" >&2; }
hb_die()  { printf '%s\n' "${C_RED}✘${C_RESET} $*" >&2; exit 1; }

hb_is_int()  { [[ $1 =~ ^[0-9]+$ ]]; }
hb_is_time() { [[ $1 =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; }
hb_is_date() { [[ $1 =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; }
hb_has()     { command -v "$1" >/dev/null 2>&1; }
hb_now()     { date +%s; }

# ── Konfigurasi ───────────────────────────────────────────────────
hb_config_defaults() {
    USER_NAME=""
    ONLY_DURING_WORK=1; QUIET_HOURS_START="22:00"; QUIET_HOURS_END="07:00"; SNOOZE_MIN=10
    WATER_ENABLED=1; WATER_INTERVAL_MIN=45; WATER_DEFAULT_ML=250; WATER_DAILY_GOAL_ML=2000
    EYE_ENABLED=1; EYE_INTERVAL_MIN=20; EYE_DURATION_SEC=20
    MOVE_ENABLED=1; MOVE_INTERVAL_MIN=30; MOVE_DURATION_MIN=3
    STRETCH_ENABLED=1; STRETCH_INTERVAL_MIN=60
    POSTURE_ENABLED=1; POSTURE_INTERVAL_MIN=45
    LONGWORK_ENABLED=1; LONGWORK_WARN_MIN=90
    FOCUS_DURATION_MIN=50; FOCUS_BREAK_MIN=10
    IDLE_DETECTION=1; IDLE_THRESHOLD_MIN=3; IDLE_BREAK_MIN=5
    AUTO_WORK_SESSION=1; AUTO_STOP_IDLE_MIN=20
    DESKTOP_NOTIFY=1; NOTIFY_SOUND=0
    TELEGRAM_ENABLED=0; TELEGRAM_BOT_TOKEN=""; TELEGRAM_CHAT_ID=""; TELEGRAM_REMINDERS=0
    DAILY_REPORT_ENABLED=1; REPORT_TIME="21:00"
    WEEKLY_REPORT_ENABLED=1; WEEKLY_REPORT_DAY=7; WEEKLY_REPORT_TIME="21:05"
    MONTHLY_REPORT_ENABLED=1; MONTHLY_REPORT_TIME="21:10"
    REPORT_ATTACH_EXPORT=1
    EXPORT_DIR=""; EXPORT_FORMATS="xlsx json md"
    DEVICE_LOG=1
    APP_TRACKING=1; APP_SAMPLE_SEC=5; APP_TRACK_TITLES=0; APP_TRACK_EXCLUDE=""
    VISION_ENABLED=0; VISION_CAMERA_INDEX=0; VISION_FPS=8; VISION_HFOV_DEG=70
    VISION_BLINK=1; VISION_POSTURE=1; VISION_AUTO_EYE_BREAK=1
    VISION_MIN_DISTANCE_CM=45; VISION_POSTURE_SEC=60; VISION_MIN_BLINK_PER_MIN=8
    VISION_ALERT_COOLDOWN_MIN=15; VISION_PAUSE_APPS="Zoom,Microsoft Teams,Webex,FaceTime,OBS Studio,Skype"
}

hb_config_load() {
    hb_config_defaults
    if [[ -f $HB_CONFIG_FILE ]]; then
        # shellcheck disable=SC1090
        . "$HB_CONFIG_FILE"
    fi
    HB_EXPORT_DIR="${EXPORT_DIR:-$HB_DATA_DIR/exports}"
    # Rapikan: chat id boleh dipisah koma (beberapa pengguna yang diizinkan)
    TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID// /}"
}

hb_config_init() {
    mkdir -p "$HB_CONFIG_DIR" "$HB_DATA_DIR" "$HB_RUN_DIR"
    if [[ ! -f $HB_CONFIG_FILE ]]; then
        cp "$HB_ROOT/config/config.example" "$HB_CONFIG_FILE"
        chmod 600 "$HB_CONFIG_FILE"
    fi
}

# hb_config_set KEY VALUE — ganti/menambah baris KEY="VALUE" di file config.
hb_config_set() {
    local key=$1 value=$2 tmp
    [[ $key =~ ^[A-Z][A-Z0-9_]*$ ]] || hb_die "Nama kunci tidak valid: $key"
    hb_config_init
    # Escape karakter yang bermakna di dalam double quote
    value=${value//\\/\\\\}; value=${value//\"/\\\"}
    value=${value//\$/\\\$}; value=${value//\`/\\\`}
    tmp="$HB_CONFIG_FILE.tmp.$$"
    HB_K="$key" HB_V="$value" awk '
        BEGIN { k = ENVIRON["HB_K"]; v = ENVIRON["HB_V"]; done = 0 }
        $0 ~ "^" k "=" { print k "=\"" v "\""; done = 1; next }
        { print }
        END { if (!done) print k "=\"" v "\"" }
    ' "$HB_CONFIG_FILE" > "$tmp" && mv "$tmp" "$HB_CONFIG_FILE"
    chmod 600 "$HB_CONFIG_FILE"
    hb_config_load
}

# ── SQLite ────────────────────────────────────────────────────────
HB_SEP=$'\x1f'

hb_python_sql() {
    local mode=$1 sql=$2
    HB_SQL_MODE="$mode" HB_SQL="$sql" HB_SQL_SEP="$HB_SEP" python3 - "$HB_DB" <<'PY'
import csv
import json
import os
import sqlite3
import sys

mode = os.environ["HB_SQL_MODE"]
sql = os.environ["HB_SQL"]
separator = os.environ["HB_SQL_SEP"]
connection = sqlite3.connect(sys.argv[1], timeout=5, isolation_level=None)
connection.execute("PRAGMA busy_timeout=5000")
statements = []
buffer = ""
for character in sql:
    buffer += character
    if character == ";" and sqlite3.complete_statement(buffer):
        statements.append(buffer)
        buffer = ""
if buffer.strip():
    statements.append(buffer)

# Seperti sqlite3 CLI: hasil SETIAP statement yang mengembalikan baris dicetak
# (mis. "BEGIN; INSERT…; SELECT changes(); DELETE…; COMMIT;").
rows, columns = [], []
try:
    for statement in statements:
        cursor = connection.execute(statement)
        if cursor.description:
            columns = [item[0] for item in cursor.description]
            rows.extend(cursor.fetchall())
    if mode == "json":
        print(json.dumps([dict(zip(columns, row)) for row in rows], ensure_ascii=False, separators=(",", ":")))
    elif mode == "csv":
        writer = csv.writer(sys.stdout, lineterminator="\n")
        writer.writerow(columns)
        writer.writerows(rows)
    else:
        for row in rows:
            print(separator.join("" if value is None else str(value) for value in row))
    connection.commit()
except Exception:
    connection.rollback()
    raise
finally:
    connection.close()
PY
}

# hb_sql "SQL"  → output baris, kolom dipisah \x1f
hb_sql() {
    if hb_has sqlite3; then
        sqlite3 -batch -noheader -separator "$HB_SEP" -cmd ".timeout 5000" "$HB_DB" "$1"
    else
        hb_python_sql plain "$1"
    fi
}

# hb_sql_mode MODE "SQL" → MODE: csv | json (dengan header)
hb_sql_mode() {
    local mode=$1 sql=$2
    if hb_has sqlite3; then
        case $mode in
            csv)  sqlite3 -batch -header -csv -cmd ".timeout 5000" "$HB_DB" "$sql" ;;
            json) sqlite3 -batch -json -cmd ".timeout 5000" "$HB_DB" "$sql" ;;
        esac
    else
        hb_python_sql "$mode" "$sql"
    fi
}

# Kutip string untuk SQL: O'Neil → 'O''Neil' ; kosong → NULL
hb_q() {
    if [[ -z ${1:-} ]]; then printf 'NULL'; return; fi
    local s=${1//\'/\'\'}
    printf "'%s'" "$s"
}

# Angka atau NULL
hb_qi() { if hb_is_int "${1:-}"; then printf '%s' "$1"; else printf 'NULL'; fi; }

hb_db_init() {
    hb_has sqlite3 || hb_has python3 || hb_die "Butuh sqlite3 CLI atau Python 3 dengan modul sqlite3."
    if ! hb_has sqlite3; then
        python3 -c 'import sqlite3' 2>/dev/null || hb_die "Modul sqlite3 Python tidak tersedia."
    fi
    mkdir -p "$HB_DATA_DIR" "$HB_RUN_DIR"
    local ver=0
    if [[ -f $HB_DB ]]; then
        ver=$(hb_sql "PRAGMA user_version;" 2>/dev/null || echo 0)
    fi
    if [[ ${ver:-0} -lt $HB_SCHEMA_VERSION ]]; then
        if hb_has sqlite3; then
            sqlite3 -batch -cmd ".timeout 5000" "$HB_DB" < "$HB_SCHEMA" >/dev/null
        else
            hb_python_sql plain "$(<"$HB_SCHEMA")" >/dev/null
        fi || hb_die "Gagal membuat database di $HB_DB"
        hb_sql "PRAGMA journal_mode=WAL;" >/dev/null
        chmod 600 "$HB_DB" 2>/dev/null || true
    fi
}

hb_state_get() {
    local v
    v=$(hb_sql "SELECT value FROM app_state WHERE key=$(hb_q "$1");")
    printf '%s' "${v:-${2:-}}"
}
hb_state_set() {
    hb_sql "INSERT INTO app_state(key,value) VALUES($(hb_q "$1"),$(hb_q "$2"))
            ON CONFLICT(key) DO UPDATE SET value=excluded.value;"
}
hb_state_del() { hb_sql "DELETE FROM app_state WHERE key=$(hb_q "$1");"; }

# ── Format waktu & tanggal ────────────────────────────────────────
HB_DAYS=(Minggu Senin Selasa Rabu Kamis Jumat Sabtu)
HB_DAYS_SHORT=(Min Sen Sel Rab Kam Jum Sab)
HB_MONTHS=("" Januari Februari Maret April Mei Juni Juli Agustus September Oktober November Desember)
HB_MONTHS_SHORT=("" Jan Feb Mar Apr Mei Jun Jul Agu Sep Okt Nov Des)

hb_today() { date +%F; }

# Aritmetika tanggal lewat SQLite agar sama di GNU & BSD date.
hb_date_add() { hb_sql "SELECT date($(hb_q "$1"), $(hb_q "$2"));"; }   # hb_date_add 2026-10-19 '-6 days'

# 2026-10-19 → "Senin, 19 Oktober 2026"
hb_fmt_date_long() {
    local d=$1 dow y m dd
    dow=$(hb_sql "SELECT strftime('%w', $(hb_q "$d"));")
    y=${d:0:4}; m=$((10#${d:5:2})); dd=$((10#${d:8:2}))
    printf '%s, %d %s %s' "${HB_DAYS[$dow]}" "$dd" "${HB_MONTHS[$m]}" "$y"
}
# 2026-10-19 → "19 Okt 2026"
hb_fmt_date_short() {
    local d=$1 m dd
    m=$((10#${d:5:2})); dd=$((10#${d:8:2}))
    printf '%d %s %s' "$dd" "${HB_MONTHS_SHORT[$m]}" "${d:0:4}"
}

# Detik → "2j 17m" / "45m" / "30d"
hb_fmt_dur() {
    local s=${1:-0} h m
    [[ $s =~ ^-?[0-9]+$ ]] || s=0
    (( s < 0 )) && s=0
    h=$((s / 3600)); m=$(((s % 3600) / 60))
    if (( h > 0 )); then printf '%dj %02dm' "$h" "$m"
    elif (( m > 0 )); then printf '%dm' "$m"
    elif (( s > 0 )); then printf '%ddtk' "$s"
    else printf '0m'; fi
}
# Detik → "02:17:35"
hb_fmt_clock() {
    local s=${1:-0}
    (( s < 0 )) && s=0
    printf '%02d:%02d:%02d' $((s / 3600)) $(((s % 3600) / 60)) $((s % 60))
}
# Detik → "04:12" (mm:ss) atau "1:04:12"
hb_fmt_countdown() {
    local s=${1:-0}
    (( s < 0 )) && s=0
    if (( s >= 3600 )); then printf '%d:%02d:%02d' $((s / 3600)) $(((s % 3600) / 60)) $((s % 60))
    else printf '%02d:%02d' $((s / 60)) $((s % 60)); fi
}

# HH:MM → menit sejak tengah malam
hb_hm_to_min() { local t=$1; printf '%d' $((10#${t%%:*} * 60 + 10#${t##*:})); }

hb_in_quiet_hours() {
    [[ -n $QUIET_HOURS_START && -n $QUIET_HOURS_END ]] || return 1
    hb_is_time "$QUIET_HOURS_START" && hb_is_time "$QUIET_HOURS_END" || return 1
    local now s e
    now=$(hb_hm_to_min "$(date +%H:%M)")
    s=$(hb_hm_to_min "$QUIET_HOURS_START"); e=$(hb_hm_to_min "$QUIET_HOURS_END")
    if (( s <= e )); then (( now >= s && now < e ))
    else (( now >= s || now < e )); fi
}

# ── Tipe aktivitas ────────────────────────────────────────────────
HB_REMINDER_TYPES="eye water move stretch posture longwork"
HB_DONE_TYPES="water eye move stretch posture break focus"

hb_type_label() {
    case $1 in
        water)    echo "Minum air" ;;
        eye)      echo "Jeda mata 20-20-20" ;;
        move)     echo "Berdiri & bergerak" ;;
        stretch)  echo "Peregangan" ;;
        posture)  echo "Cek postur" ;;
        break)    echo "Jeda / mindful break" ;;
        focus)    echo "Sesi fokus" ;;
        longwork) echo "Kerja lama tanpa jeda" ;;
        idle_break) echo "Jeda alami (idle)" ;;
        mood)     echo "Catatan energi" ;;
        *)        echo "$1" ;;
    esac
}

# Normalisasi alias: drink→water, mata→eye, dsb.
hb_norm_type() {
    case $1 in
        water|air|minum|drink) echo water ;;
        eye|eyes|mata)         echo eye ;;
        move|gerak|walk|stand) echo move ;;
        stretch|peregangan|regang) echo stretch ;;
        posture|postur)        echo posture ;;
        break|jeda|rest|mindful) echo break ;;
        focus|fokus)           echo focus ;;
        longwork)              echo longwork ;;
        *)                     echo "" ;;
    esac
}

hb_reminder_enabled() {
    case $1 in
        water) [[ $WATER_ENABLED == 1 ]] ;; eye) [[ $EYE_ENABLED == 1 ]] ;;
        move) [[ $MOVE_ENABLED == 1 ]] ;; stretch) [[ $STRETCH_ENABLED == 1 ]] ;;
        posture) [[ $POSTURE_ENABLED == 1 ]] ;; longwork) [[ $LONGWORK_ENABLED == 1 ]] ;;
        *) return 1 ;;
    esac
}

hb_reminder_interval_min() {
    case $1 in
        water) echo "$WATER_INTERVAL_MIN" ;; eye) echo "$EYE_INTERVAL_MIN" ;;
        move) echo "$MOVE_INTERVAL_MIN" ;; stretch) echo "$STRETCH_INTERVAL_MIN" ;;
        posture) echo "$POSTURE_INTERVAL_MIN" ;; longwork) echo "$LONGWORK_WARN_MIN" ;;
        *) echo 60 ;;
    esac
}

# Persentase aman (dibatasi 100)
hb_pct() {
    local a=${1:-0} b=${2:-0}
    if (( b <= 0 )); then echo 0; return; fi
    local p=$(( a * 100 / b ))
    (( p > 100 )) && p=100
    echo "$p"
}

# Bar progres: hb_bar persen lebar
hb_bar() {
    local p=${1:-0} w=${2:-20} f i out=""
    (( p > 100 )) && p=100; (( p < 0 )) && p=0
    f=$(( p * w / 100 ))
    for ((i = 0; i < w; i++)); do
        if (( i < f )); then out+="█"; else out+="░"; fi
    done
    printf '%s' "$out"
}
