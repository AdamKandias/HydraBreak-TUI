#!/usr/bin/env bash
# HydraBreak — smoke test end-to-end di direktori sementara (data asli tidak tersentuh).
# Pemakaian: ./tests/smoke.sh

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
H="$ROOT/bin/hydrabreak"
export HYDRABREAK_HOME; HYDRABREAK_HOME=$(mktemp -d "${TMPDIR:-/tmp}/hydrabreak-test.XXXXXX")
export NO_COLOR=1
DB="$HYDRABREAK_HOME/data/hydrabreak.sqlite3"
trap 'rm -rf "$HYDRABREAK_HOME"' EXIT
pass=0; fail=0

check() {  # check "deskripsi" perintah...
    local d=$1; shift
    if "$@" >/dev/null 2>&1; then pass=$((pass + 1)); echo "  ✔ $d"
    else fail=$((fail + 1)); echo "  ✘ $d"; fi
}
q() {
    if command -v sqlite3 >/dev/null; then
        sqlite3 "$DB" "$1"
    else
        python3 -c 'import sqlite3, sys
connection = sqlite3.connect(sys.argv[1])
buffer = ""
cursor = None
for line in sys.argv[2].splitlines(keepends=True):
    buffer += line
    if sqlite3.complete_statement(buffer):
        cursor = connection.execute(buffer)
        buffer = ""
if buffer.strip():
    cursor = connection.execute(buffer)
rows = cursor.fetchall() if cursor and cursor.description else []
connection.commit()
print("\n".join("|".join("" if value is None else str(value) for value in row) for row in rows))' "$DB" "$1"
    fi
}
eq() { [[ "$(q "$1")" == "$2" ]]; }

echo "HydraBreak smoke test ($HYDRABREAK_HOME)"
check "init membuat config & database"   "$H" init
check "config set"                        "$H" config set DESKTOP_NOTIFY 0
"$H" config set QUIET_HOURS_START "" >/dev/null
check "log water 250"                     "$H" log water 250 "tes"
check "water alias 300"                   "$H" water 300
check "done eye"                          "$H" done eye
check "done stretch"                      "$H" done stretch
check "done posture"                      "$H" done posture
check "mood 4"                            "$H" mood 4 "segar"
check "work start"                        "$H" work start
check "focus start 1"                     "$H" focus start 1
check "skip move"                         "$H" skip move
check "snooze water 5"                    "$H" snooze water 5
check "total air = 550"                   eq "SELECT SUM(amount_ml) FROM events WHERE event_type='water' AND status='completed';" 550
check "sesi kerja terbuka = 1"            eq "SELECT COUNT(*) FROM work_sessions WHERE ended_at IS NULL;" 1
check "tolak air tidak valid"             bash -c "! '$H' log water abc"
check "tolak jenis tidak dikenal"         bash -c "! '$H' done terbang"
check "kutip SQL aman"                    "$H" done break "it's; DROP TABLE events;--"
check "tabel events masih ada"            eq "SELECT note FROM events WHERE event_type='break';" "it's; DROP TABLE events;--"

# Simulasi waktu: mundurkan sesi & fokus agar pengingat jatuh tempo
q "UPDATE work_sessions SET started_at=datetime('now','localtime','-100 minutes');
   UPDATE app_state SET value=CAST(value AS INTEGER)-120 WHERE key='focus_started';
   DELETE FROM reminder_state;"
check "daemon tick"                       env HB_IDLE_OVERRIDE=5 "$H" daemon --once
check "fokus selesai otomatis"            eq "SELECT COUNT(*) FROM events WHERE event_type='focus' AND status='completed';" 1
check "pengingat tercatat (notified)"     eq "SELECT COUNT(*) > 0 FROM events WHERE status='notified';" 1
HB_IDLE_OVERRIDE=400 "$H" daemon --once >/dev/null 2>&1
HB_IDLE_OVERRIDE=2   "$H" daemon --once >/dev/null 2>&1
check "jeda alami (idle ≥5m) terdeteksi"  eq "SELECT COUNT(*) FROM events WHERE event_type='idle_break';" 1
HB_IDLE_OVERRIDE=1300 "$H" daemon --once >/dev/null 2>&1
check "auto-stop sesi setelah idle"       eq "SELECT COUNT(*) FROM work_sessions WHERE ended_at IS NULL;" 0

check "demo seed 7"                       "$H" demo seed 7
check "report daily"                      "$H" report daily
check "report weekly"                     "$H" report weekly
check "report monthly"                    "$H" report monthly
check "report range"                      "$H" report range "$(date +%Y-%m)-01" "$(date +%F)"
check "export daily all"                  "$H" export daily all
check "export weekly json"                "$H" export weekly json
check "export range xlsx"                 "$H" export range "$(date +%Y-%m)-01" "$(date +%F)" xlsx
E="$HYDRABREAK_HOME/data/exports"
check "file Excel dibuat"                 test -s "$E/hydrabreak_daily_$(date +%F).xlsx"
check "Excel = arsip ZIP valid"           unzip -tq "$E/hydrabreak_daily_$(date +%F).xlsx"
check "Excel berisi 4 sheet"              bash -c "unzip -l '$E/hydrabreak_daily_$(date +%F).xlsx' | grep -c 'worksheets/sheet' | grep -qx 4"
check "file Markdown dibuat"              test -s "$E/hydrabreak_daily_$(date +%F).md"
check "JSON valid (jq)"                   jq -e '.daily_summary | length == 7' "$(ls "$E"/hydrabreak_weekly_*.json | head -1)"
check "status"                            "$H" status
check "demo clear"                        "$H" demo clear
check "data demo terhapus"                eq "SELECT COUNT(*) FROM events WHERE source='demo';" 0

echo
echo "Hasil: $pass lulus, $fail gagal"
(( fail == 0 ))
