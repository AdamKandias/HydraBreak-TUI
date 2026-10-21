# shellcheck shell=bash
# HydraBreak — jembatan Bash ↔ modul kamera Python (vision/hydrabreak_vision.py).
# Python hanya dipakai untuk kamera; sisanya tetap Bash. Modul kamera menulis ke database
# yang sama, lalu daemon Bash membaca hasilnya untuk notifikasi & laporan.

HB_VISION_VENV="$HB_DATA_DIR/vision-venv"
HB_VISION_CALIB="$HB_CONFIG_DIR/vision-calibration.json"
HB_VISION_SCRIPT="$HB_ROOT/vision/hydrabreak_vision.py"

hb_vision_python() {
    if [[ -x $HB_VISION_VENV/bin/python ]]; then echo "$HB_VISION_VENV/bin/python"
    elif [[ -f $HB_VISION_VENV/Scripts/python.exe ]]; then echo "$HB_VISION_VENV/Scripts/python.exe"
    else return 1; fi
}

# Cari Python 3.9–3.12 (versi yang didukung MediaPipe). Output: perintah (bisa "py -3.12").
hb_vision_find_python() {
    local c v
    for c in python3.12 python3.11 python3.10 python3.9 "py -3.12" "py -3.11" "py -3.10" python3 python; do
        hb_has "${c%% *}" || continue
        v=$($c -c 'import sys; print(1 if (3, 9) <= sys.version_info[:2] <= (3, 12) else 0)' 2>/dev/null | tr -d '\r')
        [[ $v == 1 ]] && { echo "$c"; return 0; }
    done
    return 1
}

hb_vision_any_python() {
    local c
    for c in python3 python "py -3"; do
        hb_has "${c%% *}" && $c -c 'import sys; assert sys.version_info >= (3, 8)' 2>/dev/null && { echo "$c"; return 0; }
    done
    return 1
}

hb_vision_pip() {   # hb_vision_pip PY REQUIREMENTS
    if hb_has uv; then uv pip install --python "$1" -r "$2"
    else "$1" -m pip install --disable-pip-version-check -q -r "$2"; fi
}

hb_vision_setup() {
    local lite=${1:-} py base mode=full
    rm -rf "$HB_VISION_VENV"
    if [[ $lite != --lite ]] && hb_has uv; then
        hb_info "Membuat lingkungan Python 3.12 dengan uv…"
        uv venv -q --python 3.12 "$HB_VISION_VENV" || hb_die "uv gagal membuat venv"
    elif [[ $lite != --lite ]] && base=$(hb_vision_find_python); then
        hb_info "Membuat lingkungan Python ($base)…"
        $base -m venv "$HB_VISION_VENV" || hb_die "Gagal membuat venv. Di Ubuntu: sudo apt install python3-venv"
    elif base=$(hb_vision_any_python); then
        [[ $lite == --lite ]] || hb_warn "Python 3.9–3.12 tidak ditemukan (MediaPipe butuh versi ini) → memasang mode lite. Untuk mode penuh: pasang uv (https://docs.astral.sh/uv) atau python3.12."
        mode=lite
        $base -m venv "$HB_VISION_VENV" || hb_die "Gagal membuat venv. Di Ubuntu: sudo apt install python3-venv"
    else
        hb_die "Python 3 tidak ditemukan. Pasang Python 3.12 (atau uv) lalu ulangi."
    fi
    py=$(hb_vision_python) || hb_die "venv tidak terbentuk di $HB_VISION_VENV"
    if [[ $mode == full ]]; then
        hb_info "Memasang MediaPipe + OpenCV (±100 MB, sekali saja)…"
        if ! hb_vision_pip "$py" "$HB_ROOT/vision/requirements.txt"; then
            hb_warn "MediaPipe gagal dipasang → beralih ke mode lite (OpenCV)."
            mode=lite
        fi
    fi
    if [[ $mode == lite ]]; then
        hb_info "Memasang OpenCV (mode lite)…"
        hb_vision_pip "$py" "$HB_ROOT/vision/requirements-lite.txt" || hb_die "Gagal memasang OpenCV"
    else
        hb_info "Mengunduh model deteksi (sekali saja)…"
        GLOG_minloglevel=3 TF_CPP_MIN_LOG_LEVEL=3 "$py" -c \
            'import mediapipe as mp; mp.solutions.pose.Pose(model_complexity=0); mp.solutions.face_mesh.FaceMesh(refine_landmarks=True)' \
            >/dev/null 2>&1 || hb_warn "Model belum terunduh; akan dicoba lagi saat kamera pertama kali berjalan."
    fi
    "$py" "$(hb_native_path "$HB_VISION_SCRIPT")" selftest >/dev/null || hb_die "Selftest modul kamera gagal"
    hb_ok "Modul kamera siap (mode $mode)."
    echo
    echo "  Langkah berikutnya:"
    echo "    hydrabreak vision calibrate --preview   # rekam postur tegak sebagai acuan"
    echo "    hydrabreak vision enable                # aktifkan pemantauan di latar belakang"
    [[ $HB_OS == macos ]] && echo "  macOS: saat diminta, izinkan akses Kamera untuk Terminal (System Settings → Privacy & Security → Camera)."
    return 0
}

# Jalankan skrip Python dengan path database/config yang sesuai OS
hb_vision_exec() {
    local cmd=$1 py; shift
    py=$(hb_vision_python) || hb_die "Modul kamera belum dipasang. Jalankan: hydrabreak vision setup"
    local ex=""
    [[ ${HB_VISION_EXEC:-} == 1 ]] && ex=exec
    GLOG_minloglevel=2 TF_CPP_MIN_LOG_LEVEL=3 PYTHONUNBUFFERED=1 \
        $ex "$py" "$(hb_native_path "$HB_VISION_SCRIPT")" "$cmd" \
        --db "$(hb_native_path "$HB_DB")" --config "$(hb_native_path "$HB_CONFIG_FILE")" \
        --calib "$(hb_native_path "$HB_VISION_CALIB")" "$@"
}

hb_vision_run() {
    local pidf="$HB_RUN_DIR/vision.pid" old
    mkdir -p "$HB_RUN_DIR"
    old=$(cat "$pidf" 2>/dev/null)
    [[ -n $old ]] && kill -0 "$old" 2>/dev/null && hb_die "Modul kamera sudah berjalan (PID $old)"
    echo $$ > "$pidf"
    # exec: proses Python mewarisi PID ini, jadi `kill PID` menghentikan kamera dengan bersih
    HB_VISION_EXEC=1 hb_vision_exec run "$@"
}

# Satu query untuk semua status kamera → variabel V_*
hb_vision_load() {
    local k v
    V_heartbeat=0; V_present=""; V_last_seen=0; V_distance=""; V_blink=""; V_posture="?"; V_posture_detail=""
    V_mode=""; V_status=""; V_paused_until=0
    while IFS="$HB_SEP" read -r k v; do
        case $k in
            vision_heartbeat) V_heartbeat=${v:-0} ;; vision_present) V_present=$v ;;
            vision_last_seen) V_last_seen=${v:-0} ;; vision_distance_cm) V_distance=$v ;;
            vision_blink_rate) V_blink=$v ;; vision_posture) V_posture=$v ;;
            vision_posture_detail) V_posture_detail=$v ;; vision_mode) V_mode=$v ;;
            vision_status) V_status=$v ;; vision_paused_until) V_paused_until=${v:-0} ;;
        esac
    done < <(hb_sql "SELECT key, value FROM app_state WHERE key LIKE 'vision_%';")
}

# Kamera aktif & datanya segar (≤ 15 dtk)
hb_vision_active() {
    [[ $VISION_ENABLED == 1 ]] || return 1
    hb_vision_load
    [[ $V_status == aktif ]] && (( $(hb_now) - ${V_heartbeat:-0} <= 15 ))
}

# Idle efektif: bila kamera aktif, "tidak di depan layar" lebih akurat daripada idle keyboard/mouse.
# (Membaca dokumen tanpa mengetik tetap dihitung hadir.)
hb_vision_effective_idle() {
    local input=$1
    if hb_vision_active; then
        if [[ $V_present == 1 ]]; then echo 0
        else local a=$(( $(hb_now) - ${V_last_seen:-0} )); (( V_last_seen == 0 )) && a=$input; echo "$a"; fi
    else
        echo "$input"
    fi
}

hb_vision_pause() {
    local min=${1:-30}
    if [[ $min == off || $min == 0 ]]; then hb_state_del vision_paused_until; return; fi
    hb_is_int "$min" || hb_die "Durasi jeda harus angka menit"
    hb_state_set vision_paused_until $(( $(hb_now) + min * 60 ))
}

# Proses peringatan dari modul kamera → notifikasi (dengan cooldown, jam tenang, DND)
hb_tick_vision() {
    local now=$1 last id note val kind detail extra cd
    [[ $VISION_ENABLED == 1 ]] || return 0
    last=$(hb_state_get vision_last_alert_id 0)
    while IFS="$HB_SEP" read -r id note val; do
        [[ -n $id ]] || continue
        hb_state_set vision_last_alert_id "$id"
        kind=${note%%|*}; detail=${note#*|}
        hb_in_quiet_hours && continue
        hb_dnd_active && continue
        cd=$(hb_state_get "vision_cooldown_$kind" 0)
        (( now - ${cd:-0} < VISION_ALERT_COOLDOWN_MIN * 60 )) && continue
        hb_state_set "vision_cooldown_$kind" "$now"
        case $kind in vision_posture) extra=$detail ;; *) extra=$val ;; esac
        hb_fire_reminder "$kind" "$extra"
    done < <(hb_sql "SELECT id, note, COALESCE(value,'') FROM events
                     WHERE event_type='vision' AND status='detected' AND id > ${last:-0} ORDER BY id;")
}

hb_vision_status_text() {
    local py age
    echo "📷 HydraBreak Vision"
    if py=$(hb_vision_python); then
        echo "  Terpasang   : ya ($py)"
    else
        echo "  Terpasang   : belum — jalankan 'hydrabreak vision setup'"
    fi
    echo "  Diaktifkan  : $([[ $VISION_ENABLED == 1 ]] && echo ya || echo "tidak (hydrabreak vision enable)")"
    echo "  Kalibrasi   : $([[ -f $HB_VISION_CALIB ]] && echo "ya ($HB_VISION_CALIB)" || echo "belum (hydrabreak vision calibrate)")"
    hb_vision_load
    age=$(( $(hb_now) - ${V_heartbeat:-0} ))
    if (( V_heartbeat > 0 && age <= 15 )); then
        echo "  Status      : ${V_status:-?} (mode ${V_mode:-?})"
        if [[ $V_status == aktif ]]; then
            echo "  Hadir       : $([[ $V_present == 1 ]] && echo ya || echo "tidak (terakhir terlihat $(hb_fmt_dur $(( $(hb_now) - V_last_seen ))) lalu)")"
            echo "  Jarak layar : ${V_distance:-?} cm"
            echo "  Kedipan     : ${V_blink:-?} /menit"
            echo "  Postur      : ${V_posture:-?}${V_posture_detail:+ — $V_posture_detail}"
        fi
    else
        echo "  Status      : tidak berjalan${V_status:+ (terakhir: $V_status)}"
    fi
    (( V_paused_until > $(hb_now) )) && echo "  Dijeda s/d  : $(hb_sql "SELECT time($V_paused_until,'unixepoch','localtime');")"
    return 0
}

# Ringkasan kamera untuk laporan (rentang tanggal)
hb_vision_report_section() {
    local s=$1 e=$2 row pres blinks dist bad alerts eyecam
    row=$(hb_sql "SELECT COALESCE(SUM(CASE WHEN present_samples > 0 THEN 1 ELSE 0 END),0),
                         COALESCE(SUM(blinks),0),
                         COALESCE(CAST(ROUND(AVG(distance_cm)) AS INTEGER),''),
                         COALESCE(CAST(ROUND(SUM(bad_posture_samples)*100.0/NULLIF(SUM(posture_samples),0)) AS INTEGER),'')
                  FROM vision_minutes WHERE substr(minute,1,10) BETWEEN '$s' AND '$e';")
    IFS="$HB_SEP" read -r pres blinks dist bad <<< "$row"
    (( ${pres:-0} > 0 )) || return 0
    alerts=$(hb_sql "SELECT COUNT(*) FROM events WHERE event_type='vision' AND date(created_at) BETWEEN '$s' AND '$e';")
    eyecam=$(hb_sql "SELECT COUNT(*) FROM events WHERE event_type='eye' AND source='camera' AND date(created_at) BETWEEN '$s' AND '$e';")
    echo
    echo "📷 Kamera (perkiraan, bukan pengukuran medis):"
    echo "  Di depan layar ±$(hb_fmt_dur $((pres * 60))) · kedipan rata-rata $(( blinks / (pres > 0 ? pres : 1) ))x/menit · jarak rata-rata ${dist:-?} cm"
    echo "  Postur kurang baik ${bad:-0}% waktu · peringatan kamera $alerts · jeda mata terdeteksi kamera $eyecam"
}
