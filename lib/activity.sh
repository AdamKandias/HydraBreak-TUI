# shellcheck shell=bash
# HydraBreak — pencatatan aktivitas, sesi kerja, sesi fokus, dan state pengingat.

# Tipe yang dianggap "jeda nyata" (mereset hitungan kerja tanpa jeda)
HB_BREAK_TYPES="move stretch break idle_break"

hb_event_add() {
    # hb_event_add TYPE STATUS [AMOUNT_ML] [DURATION_SEC] [VALUE] [NOTE]
    local note=${6:-}
    note=${note//$'\n'/ }; note=${note:0:500}
    hb_sql "INSERT INTO events(event_type,status,amount_ml,duration_sec,value,source,note)
            VALUES($(hb_q "$1"),$(hb_q "$2"),$(hb_qi "${3:-}"),$(hb_qi "${4:-}"),$(hb_qi "${5:-}"),$(hb_q "$HB_SOURCE"),$(hb_q "$note"));"
}

# Set kolom reminder_state (membuat baris bila belum ada)
hb_rs_set() {
    local r=$1 col=$2 val=$3
    hb_sql "INSERT INTO reminder_state(reminder,$col) VALUES($(hb_q "$r"),$val)
            ON CONFLICT(reminder) DO UPDATE SET $col=excluded.$col;"
}

# Tandai aktivitas selesai + reset timer pengingat yang relevan
hb_mark_done() {
    local type=$1 note=${2:-} amount=${3:-} duration=${4:-} now
    now=$(hb_now)
    hb_event_add "$type" completed "$amount" "$duration" "" "$note"
    case " $HB_REMINDER_TYPES " in
        *" $type "*) hb_sql "INSERT INTO reminder_state(reminder,last_done_at,snooze_until) VALUES($(hb_q "$type"),$now,0)
                             ON CONFLICT(reminder) DO UPDATE SET last_done_at=$now, snooze_until=0;" ;;
    esac
    hb_after_break "$type" "$now"
}

# Jeda gerak/istirahat juga mereset pengingat "kerja lama"; jeda alami mereset mata/gerak/postur.
hb_after_break() {
    local type=$1 now=$2 r
    case " $HB_BREAK_TYPES " in *" $type "*) hb_rs_set longwork last_done_at "$now" ;; esac
    case $type in
        idle_break) for r in eye move posture; do hb_rs_set "$r" last_done_at "$now"; done ;;
        move|stretch) hb_rs_set eye last_done_at "$now" ;;
    esac
}

hb_mark_skip() {
    local type=$1
    hb_event_add "$type" skipped "" "" "" "${2:-}"
    hb_sql "INSERT INTO reminder_state(reminder,last_notified_at,snooze_until) VALUES($(hb_q "$type"),$(hb_now),0)
            ON CONFLICT(reminder) DO UPDATE SET last_notified_at=excluded.last_notified_at, snooze_until=0;"
}

hb_mark_snooze() {
    local type=$1 min=${2:-$SNOOZE_MIN}
    hb_is_int "$min" || min=$SNOOZE_MIN
    hb_event_add "$type" snoozed "" $((min * 60)) "" ""
    hb_rs_set "$type" snooze_until $(( $(hb_now) + min * 60 ))
}

hb_log_water() {
    local ml=${1:-$WATER_DEFAULT_ML} note=${2:-}
    hb_is_int "$ml" || hb_die "Jumlah air harus angka (ml): $ml"
    (( ml > 0 && ml <= 5000 )) || hb_die "Jumlah air di luar batas wajar (1–5000 ml): $ml"
    hb_mark_done water "$note" "$ml"
}

hb_log_mood() {
    local v=$1 note=${2:-}
    [[ $v =~ ^[1-5]$ ]] || hb_die "Nilai energi harus 1–5"
    hb_event_add mood completed "" "" "$v" "$note"
}

# ── Sesi kerja ────────────────────────────────────────────────────
# Output: "id<SEP>epoch_mulai<SEP>active_sec" atau kosong
hb_work_current() {
    hb_sql "SELECT id, CAST(strftime('%s', started_at, 'utc') AS INTEGER), active_sec
            FROM work_sessions WHERE ended_at IS NULL ORDER BY id DESC LIMIT 1;"
}

hb_work_start() {
    local note=${1:-}
    if [[ -n $(hb_work_current) ]]; then return 1; fi
    hb_sql "INSERT INTO work_sessions(source,note) VALUES($(hb_q "$HB_SOURCE"),$(hb_q "$note"));"
    local now; now=$(hb_now)
    # Timer pengingat dihitung dari awal sesi
    hb_state_set work_started_epoch "$now"
}

# hb_work_stop [MUNDUR_DETIK] — mundur dipakai saat auto-stop karena idle
hb_work_stop() {
    local back=${1:-0} cur id
    cur=$(hb_work_current)
    [[ -n $cur ]] || return 1
    id=${cur%%"$HB_SEP"*}
    hb_sql "UPDATE work_sessions
            SET ended_at = MAX(started_at, datetime('now','localtime','-$back seconds'))
            WHERE id=$id;"
    hb_state_del work_started_epoch
}

hb_work_add_active() {
    local sec=$1 cur id
    cur=$(hb_work_current); [[ -n $cur ]] || return 0
    id=${cur%%"$HB_SEP"*}
    hb_sql "UPDATE work_sessions SET active_sec = active_sec + $sec WHERE id=$id;"
}

# Epoch jeda nyata terakhir hari ini (0 bila belum ada)
hb_last_break_epoch() {
    local v
    v=$(hb_sql "SELECT COALESCE(MAX(CAST(strftime('%s', created_at, 'utc') AS INTEGER)),0) FROM events
                WHERE status='completed' AND event_type IN ('move','stretch','break','idle_break')
                  AND created_at >= date('now','localtime');")
    echo "${v:-0}"
}

# ── Sesi fokus ────────────────────────────────────────────────────
hb_focus_start() {
    local min=${1:-$FOCUS_DURATION_MIN}
    hb_is_int "$min" && (( min > 0 && min <= 600 )) || hb_die "Durasi fokus harus 1–600 menit"
    [[ -z $(hb_state_get focus_started) ]] || return 1
    hb_state_set focus_planned_min "$min"
    hb_state_set focus_started "$(hb_now)"
}

# Output: "mulai<SEP>rencana_menit" atau kosong
hb_focus_current() {
    hb_sql "SELECT a.value, COALESCE(b.value,'$FOCUS_DURATION_MIN') FROM app_state a
            LEFT JOIN app_state b ON b.key='focus_planned_min'
            WHERE a.key='focus_started';"
}

# Akhiri fokus secara atomik. Mode: complete (hanya jika waktunya habis) | stop
# Return 0 jika ada sesi yang diakhiri.
hb_focus_finish() {
    local mode=$1 now cond status out from
    now=$(hb_now)
    if [[ $mode == complete ]]; then
        cond="AND $now - CAST(a.value AS INTEGER) >= CAST(COALESCE(b.value,'$FOCUS_DURATION_MIN') AS INTEGER) * 60"
        status=completed
    else
        cond=""; status=interrupted
    fi
    from="FROM app_state a LEFT JOIN app_state b ON b.key='focus_planned_min' WHERE a.key='focus_started' $cond"
    # Satu transaksi: TUI dan daemon bisa memanggil bersamaan tanpa mencatat dua kali.
    out=$(hb_sql "BEGIN IMMEDIATE;
        INSERT INTO events(event_type,status,duration_sec,source,note)
            SELECT 'focus', '$status',
                   MIN($now - CAST(a.value AS INTEGER), CAST(COALESCE(b.value,'$FOCUS_DURATION_MIN') AS INTEGER) * 60),
                   $(hb_q "$HB_SOURCE"), 'rencana ' || COALESCE(b.value,'$FOCUS_DURATION_MIN') || ' menit'
            $from;
        SELECT changes();
        DELETE FROM app_state WHERE key='focus_started' AND EXISTS (SELECT 1 $from);
        DELETE FROM app_state WHERE key='focus_planned_min'
            AND NOT EXISTS (SELECT 1 FROM app_state WHERE key='focus_started');
        COMMIT;")
    [[ ${out:-0} -ge 1 ]]
}

# ── Jangan ganggu ─────────────────────────────────────────────────
hb_dnd_until() { local v; v=$(hb_state_get dnd_until 0); echo "${v:-0}"; }
hb_dnd_active() { (( $(hb_dnd_until) > $(hb_now) )); }
hb_dnd_set() {
    local min=$1
    if [[ $min == off || $min == 0 ]]; then hb_state_del dnd_until; return; fi
    hb_is_int "$min" || hb_die "Durasi DND harus angka menit atau 'off'"
    hb_state_set dnd_until $(( $(hb_now) + min * 60 ))
}

# ── Jadwal pengingat ──────────────────────────────────────────────
# Memuat reminder_state ke variabel RS_<tipe>_N / _D / _S
hb_rs_load() {
    local r n d s
    for r in $HB_REMINDER_TYPES; do
        eval "RS_${r}_N=0 RS_${r}_D=0 RS_${r}_S=0"
    done
    while IFS="$HB_SEP" read -r r n d s; do
        [[ -n $r ]] || continue
        case " $HB_REMINDER_TYPES " in *" $r "*) ;; *) continue ;; esac
        eval "RS_${r}_N=${n:-0} RS_${r}_D=${d:-0} RS_${r}_S=${s:-0}"
    done < <(hb_sql "SELECT reminder,last_notified_at,last_done_at,snooze_until FROM reminder_state;")
}

# Titik awal hitungan pengingat: awal sesi kerja, atau awal daemon bila ONLY_DURING_WORK=0.
# Output kosong = pengingat tidak berjalan (tidak ada sesi kerja).
hb_reminder_base() {
    local cur
    cur=$(hb_work_current)
    if [[ -n $cur ]]; then
        cur=${cur#*"$HB_SEP"}; echo "${cur%%"$HB_SEP"*}"
    elif [[ $ONLY_DURING_WORK != 1 ]]; then
        hb_state_get daemon_started "$(hb_now)"
    fi
}

# hb_reminder_due_in TYPE NOW BASE → detik sampai jatuh tempo (≤0 = sekarang)
# Panggil hb_rs_load lebih dulu.
hb_reminder_due_in() {
    local r=$1 now=$2 base=$3 n d s ref interval
    eval "n=\$RS_${r}_N d=\$RS_${r}_D s=\$RS_${r}_S"
    if (( s > 0 )); then echo $(( s - now )); return; fi
    ref=$base
    (( d > ref )) && ref=$d
    (( n > ref )) && ref=$n
    interval=$(hb_reminder_interval_min "$r")
    echo $(( ref + interval * 60 - now ))
}
