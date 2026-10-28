# shellcheck shell=bash
# HydraBreak — log aktivitas perangkat: nyala/mati, tidur/bangun, layar dikunci,
# idle↔aktif, USB colok/cabut, jaringan, charger & baterai. Disimpan di device_events.
#
#   kind      event
#   power   : boot | shutdown | sleep | resume | daemon_start | daemon_stop
#   screen  : lock | unlock
#   presence: idle | active
#   usb     : plug | unplug
#   network : connect | disconnect
#   battery : ac_on | ac_off | low
#
# Perangkat keras dibaca di Linux (sysfs/nmcli) & macOS (ioreg/pmset).
# ponytail: Windows hanya lock/idle/tidur/daemon — USB/jaringan/baterai butuh probe PowerShell, tambah bila diminta.

# hb_dev_add KIND EVENT [DETAIL] [EPOCH]
hb_dev_add() {
    local ts="datetime('now','localtime')"
    hb_is_int "${4:-}" && ts="datetime($4,'unixepoch','localtime')"
    hb_sql "INSERT INTO device_events(kind,event,detail,created_at) VALUES($(hb_q "$1"),$(hb_q "$2"),$(hb_q "${3:-}"),$ts);"
}

# ── Nyala/mati & daemon ───────────────────────────────────────────
hb_dev_boot_epoch() {
    case $HB_OS in
        linux|wsl) awk '/^btime/ {print $2; exit}' /proc/stat 2>/dev/null ;;
        macos) sysctl -n kern.boottime 2>/dev/null | sed -n 's/.*sec = \([0-9]*\).*/\1/p' ;;
    esac
}

# Dipanggil saat daemon mulai. LAST_HB = heartbeat terakhir sebelum daemon berhenti.
hb_dev_daemon_start() {
    local last_hb=${1:-0} boot prev
    [[ $DEVICE_LOG == 1 ]] || return 0
    boot=$(hb_dev_boot_epoch); prev=$(hb_state_get dev_boot)
    # btime bisa bergeser ±1 dtk antar-baca → anggap boot baru bila beda > 60 dtk
    if hb_is_int "$boot" && hb_is_int "$prev" && (( boot - prev > 60 )); then
        hb_is_int "$last_hb" && (( last_hb > prev && last_hb < boot )) && hb_dev_add power shutdown "" "$last_hb"
        hb_dev_add power boot "" "$boot"
    fi
    hb_is_int "$boot" && hb_state_set dev_boot "$boot"
    hb_dev_add power daemon_start
}

hb_dev_daemon_stop() { [[ $DEVICE_LOG == 1 ]] && hb_dev_add power daemon_stop; }

# Laptop tidur: celah heartbeat jauh lebih lama dari interval tick
hb_dev_suspend_check() {
    local now=$1 last=$2
    [[ $DEVICE_LOG == 1 ]] || return 0
    (( now - last > HB_TICK_SEC * 3 )) || return 0
    hb_dev_add power sleep "" "$last"
    hb_dev_add power resume "$(hb_fmt_dur $((now - last)))" "$now"
}

# ── Layar & kehadiran (tiap sampel sensor) ────────────────────────
DEV_STATE=""   # "terkunci|aktif" sampel terakhir (cache; salinan di app_state.dev_state)

hb_dev_sample() {
    local now=$1 idle=$2 locked=${3:-0} active=1 st pl pa
    [[ $DEVICE_LOG == 1 ]] || return 0
    hb_is_int "$idle" || idle=-1
    [[ $locked == 1 ]] || locked=0
    (( idle >= IDLE_THRESHOLD_MIN * 60 )) && active=0
    st="$locked|$active"
    [[ -n $DEV_STATE ]] || DEV_STATE=$(hb_state_get dev_state)
    [[ $st == "$DEV_STATE" ]] && return 0
    if [[ -n $DEV_STATE ]]; then
        IFS='|' read -r pl pa <<< "$DEV_STATE"
        [[ $locked != "$pl" ]] && hb_dev_add screen "$( ((locked)) && echo lock || echo unlock)" "" "$now"
        if [[ $active != "$pa" ]]; then
            if (( active )); then hb_dev_add presence active "" "$now"
            else hb_dev_add presence idle "" $((now - idle)); fi    # mulai idle = saat input terakhir
        fi
    fi
    DEV_STATE=$st; hb_state_set dev_state "$st"
}

# ── Perangkat keras (tiap tick daemon) ────────────────────────────
hb_dev_usb_list() {
    local d m p
    case $HB_OS in
        linux)
            for d in /sys/bus/usb/devices/*; do
                [[ ${d##*/} =~ ^[0-9]+-[0-9.]+$ && -r $d/idVendor ]] || continue   # perangkat, bukan hub akar/antarmuka
                m=""; p=""; [[ -r $d/manufacturer ]] && m=$(<"$d/manufacturer"); [[ -r $d/product ]] && p=$(<"$d/product")
                printf '%s\n' "${p:-$(<"$d/idVendor"):$(<"$d/idProduct")}${m:+ ($m)}"
            done 2>/dev/null ;;
        macos) ioreg -p IOUSB -w0 2>/dev/null | sed -n 's/^[ |+-]*o \(.*\)@.*/\1/p' | grep -v 'Root Hub' ;;
    esac | tr '|' '/' | sort
}

hb_dev_net_list() {
    local i f
    case $HB_OS in
        linux)
            if hb_has nmcli; then
                nmcli -t -f NAME,TYPE con show --active 2>/dev/null \
                    | awk -F: '$NF ~ /wireless|ethernet|vpn|wireguard|gsm|bluetooth/ {sub(/:[^:]*$/, ""); print}'
            else
                for i in /sys/class/net/*; do   # hanya kartu fisik yang menyala
                    [[ -e $i/device && $(<"$i/operstate") == up ]] 2>/dev/null && echo "${i##*/}"
                done
            fi ;;
        macos)
            i=$(route -n get default 2>/dev/null | awk '/interface:/ {print $2}')
            [[ -n $i ]] && { f=$(ipconfig getsummary "$i" 2>/dev/null | awk -F' SSID : ' '/ SSID : / {print $2; exit}'); echo "${f:-$i}"; } ;;
    esac | tr '|' '/' | sort
}

# Keluaran: "AC PERSEN" (AC 1/0, kosong bila tak ada baterai)
hb_dev_power() {
    local ac="" pct="" f
    case $HB_OS in
        linux)
            for f in /sys/class/power_supply/*; do
                case $(<"$f/type") in
                    Mains) ac=$(<"$f/online") ;;
                    Battery) pct=$(<"$f/capacity") ;;
                esac
            done 2>/dev/null ;;
        macos)
            f=$(pmset -g batt 2>/dev/null)
            [[ $f == *"AC Power"* ]] && ac=1 || ac=0
            pct=$(printf '%s' "$f" | sed -n 's/.*[^0-9]\([0-9]\{1,3\}\)%.*/\1/p' | head -1) ;;
    esac
    hb_is_int "$pct" && echo "$ac $pct"
}

# hb_dev_diff STATE_KEY KIND EV_ADD EV_DEL "DAFTAR" — catat baris yang muncul/hilang
hb_dev_diff() {
    local key=$1 kind=$2 add=$3 del=$4 cur=$5 prev x
    prev=$(hb_state_get "$key" __none__)
    hb_state_set "$key" "$(printf '%s' "$cur" | tr '\n' '|')"
    [[ $prev == __none__ ]] && return 0             # sampel pertama: hanya simpan
    prev=$(printf '%s' "$prev" | tr '|' '\n')
    while IFS= read -r x; do [[ -n $x ]] && ! hb_in_set "$x" "$prev" && hb_dev_add "$kind" "$add" "$x"; done <<< "$cur"
    while IFS= read -r x; do [[ -n $x ]] && ! hb_in_set "$x" "$cur" && hb_dev_add "$kind" "$del" "$x"; done <<< "$prev"
    return 0
}

hb_tick_device() {
    local ac pct prev pac ppct
    [[ $DEVICE_LOG == 1 ]] || return 0
    hb_dev_diff dev_usb usb plug unplug "$(hb_dev_usb_list)"
    hb_dev_diff dev_net network connect disconnect "$(hb_dev_net_list)"
    read -r ac pct <<< "$(hb_dev_power)"
    [[ -n $pct ]] || return 0
    prev=$(hb_state_get dev_power); hb_state_set dev_power "$ac $pct"
    [[ -n $prev ]] || return 0
    read -r pac ppct <<< "$prev"
    [[ -n $ac && $ac != "$pac" ]] && hb_dev_add battery "$( ((ac)) && echo ac_on || echo ac_off)" "$pct%"
    if [[ $ac != 1 ]] && { (( pct <= 20 && ppct > 20 )) || (( pct <= 10 && ppct > 10 )); }; then
        hb_dev_add battery low "$pct%"
    fi
    return 0
}

# ── Linimasa gabungan (CLI `hydrabreak timeline [tanggal]`) ───────
hb_dev_label() {
    case $1 in
        power:boot) echo "🔌 Perangkat dinyalakan" ;;       power:shutdown) echo "⏻  Perangkat dimatikan" ;;
        power:sleep) echo "🌙 Tidur (suspend)" ;;             power:resume) echo "☀  Bangun dari tidur" ;;
        power:daemon_start) echo "▶  Daemon mulai" ;;         power:daemon_stop) echo "■  Daemon berhenti" ;;
        screen:lock) echo "🔒 Layar dikunci" ;;               screen:unlock) echo "🔓 Layar dibuka" ;;
        presence:idle) echo "💤 Mulai idle" ;;                presence:active) echo "⌨  Aktif kembali" ;;
        usb:plug) echo "🔗 USB dicolok" ;;                    usb:unplug) echo "⛓  USB dicabut" ;;
        network:connect) echo "📶 Jaringan tersambung" ;;     network:disconnect) echo "📵 Jaringan terputus" ;;
        battery:ac_on) echo "🔋 Charger dicolok" ;;           battery:ac_off) echo "🪫 Charger dicabut" ;;
        battery:low) echo "⚠  Baterai lemah" ;;
        app:open) echo "🪟 Aplikasi dibuka" ;;                app:close) echo "✖  Aplikasi ditutup" ;;
        work:start) echo "💼 Sesi kerja mulai" ;;             work:stop) echo "💼 Sesi kerja selesai" ;;
        *) echo "$1" ;;
    esac
}

hb_device_timeline() {
    local d=${1:-$(hb_today)} t kind ev detail n=0
    hb_is_date "$d" || hb_die "Format tanggal harus YYYY-MM-DD"
    echo "🕒 Linimasa perangkat — $(hb_fmt_date_long "$d")"
    echo
    while IFS="$HB_SEP" read -r t kind ev detail; do
        [[ -n $t ]] || continue
        n=$((n + 1))
        if [[ $kind == activity ]]; then
            printf '  %s  %-24s %s\n' "$t" "✅ $(hb_type_label "${ev%%:*}")" "${ev#*:}${detail:+ · $detail}"
        else
            printf '  %s  %-24s %s\n' "$t" "$(hb_dev_label "$kind:$ev")" "$detail"
        fi
    done < <(hb_sql "
        SELECT created_at AS t, kind, event, COALESCE(detail,'') FROM device_events WHERE date(created_at)='$d'
        UNION ALL SELECT created_at, 'app', event, app FROM app_events WHERE date(created_at)='$d'
        UNION ALL SELECT started_at, 'work', 'start', COALESCE(note,'') FROM work_sessions WHERE date(started_at)='$d'
        UNION ALL SELECT ended_at, 'work', 'stop', '' FROM work_sessions WHERE date(ended_at)='$d'
        UNION ALL SELECT created_at, 'activity', event_type || ':' || status,
                         TRIM(COALESCE(amount_ml || ' ml ','') || COALESCE(note,''))
                  FROM events WHERE date(created_at)='$d' AND event_type <> 'vision'
        ORDER BY t;" | awk -F"$HB_SEP" -v OFS="$HB_SEP" '{ $1 = substr($1, 12, 8); print }')
    (( n )) || echo "  (belum ada catatan — pastikan daemon berjalan: hydrabreak install-service)"
    [[ $DEVICE_LOG == 1 ]] || { echo; echo "Log perangkat dimatikan (DEVICE_LOG=0)."; }
}
