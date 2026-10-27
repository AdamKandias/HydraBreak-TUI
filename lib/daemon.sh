# shellcheck shell=bash
# HydraBreak — daemon latar belakang: pengingat, pelacakan sesi, laporan terjadwal.

HB_TICK_SEC=${HB_TICK_SEC:-30}

hb_daemon_running() {
    local pid hbeat
    pid=$(cat "$HB_RUN_DIR/daemon.pid" 2>/dev/null)
    [[ -n $pid ]] && kill -0 "$pid" 2>/dev/null || return 1
    hbeat=$(hb_state_get daemon_heartbeat 0)
    (( $(hb_now) - ${hbeat:-0} < 120 ))
}

# Kirim pengingat ke desktop (+ Telegram bila diaktifkan)
hb_fire_reminder() {
    local r=$1 extra=${2:-} msg title body
    msg=$(hb_reminder_message "$r" "$extra")
    title=${msg%%"$HB_SEP"*}; body=${msg#*"$HB_SEP"}
    hb_log "Pengingat: $r"
    hb_notify "$title" "$body" "$r"
    if [[ $TELEGRAM_REMINDERS == 1 ]] && hb_tg_ready; then
        hb_tg_send_reminder "$r" "$title" "$body" >/dev/null 2>&1 &
    fi
}

# Pelacakan sesi kerja & idle. Variabel: HB_IDLE (detik, -1 = tidak diketahui)
hb_tick_session() {
    local now=$1 elapsed=$2 cur peak thr
    # Idle dari sensor (aliran daemon) atau dibaca langsung; kamera (bila aktif) lebih akurat
    HB_IDLE=${HB_IDLE_SAMPLE:-$(hb_idle_seconds)}
    HB_IDLE=$(hb_vision_effective_idle "$HB_IDLE")
    cur=$(hb_work_current)
    thr=$((IDLE_THRESHOLD_MIN * 60))
    if (( HB_IDLE < 0 )); then
        # Tidak ada deteksi idle → seluruh waktu sesi dianggap aktif
        [[ -n $cur ]] && hb_work_add_active "$elapsed"
        return
    fi
    if (( HB_IDLE < thr )); then
        # Pengguna aktif
        peak=$(hb_state_get idle_peak 0)
        if (( peak >= IDLE_BREAK_MIN * 60 )); then
            HB_SOURCE=auto hb_mark_done idle_break "tidak aktif $(hb_fmt_dur "$peak")" "" "$peak"
            hb_log "Jeda alami terdeteksi: $(hb_fmt_dur "$peak")"
        fi
        (( peak > 0 )) && hb_state_del idle_peak
        if [[ -z $cur && $AUTO_WORK_SESSION == 1 ]]; then
            HB_SOURCE=auto hb_work_start "otomatis" && hb_log "Sesi kerja otomatis dimulai"
        elif [[ -n $cur ]]; then
            hb_work_add_active "$elapsed"
        fi
    else
        # Pengguna idle
        (( HB_IDLE >= IDLE_BREAK_MIN * 60 )) && hb_state_set idle_peak "$HB_IDLE"
        if [[ -n $cur && $AUTO_WORK_SESSION == 1 ]] && (( HB_IDLE >= AUTO_STOP_IDLE_MIN * 60 )); then
            hb_work_stop "$HB_IDLE" && hb_log "Sesi kerja otomatis diakhiri (idle $(hb_fmt_dur "$HB_IDLE"))"
        fi
    fi
}

hb_tick_reminders() {
    local now=$1 base r due extra lb
    hb_focus_finish complete && hb_fire_reminder focus_done
    hb_in_quiet_hours && return
    hb_dnd_active && return
    (( HB_IDLE >= IDLE_THRESHOLD_MIN * 60 )) && return
    base=$(hb_reminder_base)
    [[ -n $base ]] || return
    hb_rs_load
    for r in $HB_REMINDER_TYPES; do
        hb_reminder_enabled "$r" || continue
        # Saat kamera aktif, postur dipantau langsung → pengingat berkala postur tidak perlu
        [[ $r == posture && $VISION_POSTURE == 1 ]] && hb_vision_active && continue
        due=$(hb_reminder_due_in "$r" "$now" "$base")
        (( due > 0 )) && continue
        extra=""
        if [[ $r == longwork ]]; then
            lb=$(hb_last_break_epoch); (( lb < base )) && lb=$base
            extra=$(hb_fmt_dur $((now - lb)))
        fi
        hb_fire_reminder "$r" "$extra"
        hb_event_add "$r" notified
        hb_sql "INSERT INTO reminder_state(reminder,last_notified_at,snooze_until) VALUES('$r',$now,0)
                ON CONFLICT(reminder) DO UPDATE SET last_notified_at=$now, snooze_until=0;"
        # Satu notifikasi per tick agar tidak menumpuk
        break
    done
}

# Laporan terjadwal. Mengirim ke Telegram bila aktif, dan selalu menyimpan ekspor.
hb_tick_reports() {
    local today hm dow
    today=$(hb_today); hm=$(date +%H:%M); dow=$(date +%u)
    if [[ $DAILY_REPORT_ENABLED == 1 ]] && hb_is_time "$REPORT_TIME" \
       && [[ ! $hm < $REPORT_TIME ]] && [[ $(hb_state_get last_daily_report) != "$today" ]]; then
        hb_state_set last_daily_report "$today"
        hb_scheduled_report daily ""
    fi
    if [[ $WEEKLY_REPORT_ENABLED == 1 && $dow == "$WEEKLY_REPORT_DAY" ]] && hb_is_time "$WEEKLY_REPORT_TIME" \
       && [[ ! $hm < $WEEKLY_REPORT_TIME ]] && [[ $(hb_state_get last_weekly_report) != "$today" ]]; then
        hb_state_set last_weekly_report "$today"
        hb_scheduled_report weekly ""
    fi
    if [[ $MONTHLY_REPORT_ENABLED == 1 && $(date +%d) == 01 ]] && hb_is_time "$MONTHLY_REPORT_TIME" \
       && [[ ! $hm < $MONTHLY_REPORT_TIME ]] && [[ $(hb_state_get last_monthly_report) != "$today" ]]; then
        hb_state_set last_monthly_report "$today"
        hb_scheduled_report monthly "$(hb_sql "SELECT strftime('%Y-%m', date('now','localtime','-1 month'));")"
    fi
}

hb_scheduled_report() {
    local period=$1 arg=$2 files f
    hb_log "Laporan terjadwal: $period"
    files=$(hb_export "$period" "" "$arg" 2>/dev/null)
    if hb_tg_ready; then
        if hb_tg_send "$(hb_report "$period" "$arg")" && [[ $REPORT_ATTACH_EXPORT == 1 ]]; then
            while IFS= read -r f; do [[ -n $f ]] && hb_tg_send_doc "$f"; done <<< "$files"
        fi
    else
        hb_notify "📊 Laporan HydraBreak siap" "Laporan $period tersimpan di $HB_EXPORT_DIR"
    fi
}

hb_daemon_tick() {
    local now last elapsed
    hb_config_load
    now=$(hb_now)
    last=$(hb_state_get daemon_heartbeat "$now")
    elapsed=$((now - last))
    hb_dev_suspend_check "$now" "$last"
    (( elapsed < 0 || elapsed > HB_TICK_SEC * 3 )) && elapsed=$HB_TICK_SEC   # setelah suspend
    hb_state_set daemon_heartbeat "$now"
    hb_tick_session "$now" "$elapsed"
    hb_tick_vision "$now"
    hb_tick_reminders "$now"
    hb_tick_reports
    hb_tick_device
}

# Satu sampel sensor (dipakai `daemon --once` & pengujian)
hb_sample_once() {
    local idle apps
    idle=$(hb_idle_seconds)
    if hb_is_windowsish && [[ -z ${HB_APP_OVERRIDE:-} ]]; then
        IFS="$HB_SEP" read -r idle S_APP S_TITLE apps S_LOCKED <<< \
            "$(hb_powershell -File "$(hb_native_path "$HB_ROOT/platform/windows/sensor.ps1")" -Once -Titles "$APP_TRACK_TITLES" 2>/dev/null | tr -d '\r')"
        [[ -n ${HB_IDLE_OVERRIDE:-} ]] && idle=$HB_IDLE_OVERRIDE
    else
        hb_sample_window
        apps=$(printf '%s' "$S_APPS" | tr '\n' $'\x1e')
    fi
    idle=$(hb_vision_effective_idle "${idle:--1}")
    hb_apps_sample "$(hb_now)" "$idle" "$S_APP" "$S_TITLE" "$apps" "${S_LOCKED:-0}"
    hb_dev_sample "$(hb_now)" "$idle" "${S_LOCKED:-0}"
}

hb_daemon() {
    local pidf="$HB_RUN_DIR/daemon.pid" old line idle app title apps locked now eff last_tick
    mkdir -p "$HB_RUN_DIR"
    if [[ -f $pidf ]]; then
        old=$(cat "$pidf" 2>/dev/null)
        if [[ -n $old ]] && kill -0 "$old" 2>/dev/null; then
            hb_die "Daemon sudah berjalan (PID $old)"
        fi
    fi
    echo $$ > "$pidf"
    HB_DAEMON_PID=$$
    trap 'hb_apps_close "$(hb_now)"; hb_apps_state_save "$(hb_now)"; hb_dev_daemon_stop; rm -f "$pidf"; hb_log "Daemon berhenti"; exit 0' INT TERM
    HB_SOURCE=daemon
    hb_state_set daemon_started "$(hb_now)"
    hb_dev_daemon_start "$(hb_state_get daemon_heartbeat 0)"
    hb_state_del daemon_heartbeat
    hb_log "HydraBreak daemon v$HB_VERSION · $(hb_os_label)"
    hb_log "Idle: $(hb_idle_method) · aplikasi: $([[ $APP_TRACKING == 1 ]] && hb_app_method || echo nonaktif) · notifikasi: $(hb_notify_backend)"
    hb_daemon_tick
    last_tick=$(hb_now)
    # Sensor mengirim satu baris tiap APP_SAMPLE_SEC detik; pengingat dicek tiap HB_TICK_SEC detik.
    while :; do
        while IFS= read -r line; do
            line=${line%$'\r'}
            IFS="$HB_SEP" read -r idle app title apps locked <<< "$line"
            hb_is_int "$idle" || idle=-1
            now=$(hb_now)
            HB_IDLE_SAMPLE=$idle
            eff=$(hb_vision_effective_idle "$idle")
            hb_apps_sample "$now" "$eff" "$app" "$title" "$apps" "${locked:-0}"
            hb_dev_sample "$now" "$eff" "${locked:-0}"
            if (( now - last_tick >= HB_TICK_SEC )); then
                hb_daemon_tick
                last_tick=$now
            fi
        done < <(hb_sensor_stream "${APP_SAMPLE_SEC:-5}")
        hb_log "Aliran sensor berhenti — dimulai ulang dalam 5 dtk"
        sleep 5
    done
}
