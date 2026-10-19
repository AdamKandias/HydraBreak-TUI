# shellcheck shell=bash
# HydraBreak — notifikasi desktop, teks pengingat, dan deteksi idle.

# Pilih satu tips acak dari argumen
hb_pick() { local n=$#; (( n > 0 )) || return; local i=$(( RANDOM % n + 1 )); printf '%s' "${!i}"; }

# Judul & isi pengingat. Output: "judul<SEP>isi"
hb_reminder_message() {
    local r=$1 extra=${2:-} t b
    case $r in
        eye)
            t="👁 Istirahatkan mata (20-20-20)"
            b="Alihkan pandangan ke objek sejauh ±6 meter selama ${EYE_DURATION_SEC} detik. Jangan lupa berkedip." ;;
        water)
            t="💧 Waktunya minum"
            b=$(hb_pick "Minum segelas air (±${WATER_DEFAULT_ML} ml), lalu catat." \
                        "Fokus boleh, dehidrasi jangan. Ambil beberapa teguk air." \
                        "Botolmu masih penuh? Saatnya minum sebentar.") ;;
        move)
            t="🚶 Berdiri & bergerak"
            b=$(hb_pick "Berdiri dan berjalan ringan ${MOVE_DURATION_MIN} menit — ke dapur, isi botol, atau naik-turun tangga." \
                        "Sudah ${MOVE_INTERVAL_MIN} menit duduk. Berdiri, rentangkan badan, jalan sebentar." \
                        "Active microbreak: ${MOVE_DURATION_MIN} menit aktivitas ringan.") ;;
        stretch)
            t="🤸 Peregangan"
            b=$(hb_pick "Putar bahu ke belakang 10x, lalu tarik dagu ke belakang perlahan (chin tuck)." \
                        "Regangkan pergelangan tangan: luruskan lengan, tarik jari ke belakang 15 detik tiap sisi." \
                        "Miringkan kepala ke kanan & kiri perlahan, tahan 15 detik. Jangan dipaksa." \
                        "Berdiri, tangan di pinggang, condongkan badan sedikit ke belakang untuk punggung.") ;;
        posture)
            t="🪑 Cek postur"
            b="Punggung tersangga, bahu rileks, pergelangan netral, kaki menapak, atas layar ≈ setinggi mata." ;;
        longwork)
            t="⏳ Sudah lama tanpa jeda"
            b="Kamu sudah bekerja ${extra:-lama} tanpa jeda gerak. Ambil istirahat beberapa menit." ;;
        focus_done)
            t="🎯 Sesi fokus selesai"
            b="Kerja bagus! Ambil jeda ${FOCUS_BREAK_MIN} menit: berdiri, minum, lihat jauh." ;;
        *) t="HydraBreak"; b="$extra" ;;
    esac
    printf '%s%s%s' "$t" "$HB_SEP" "$b"
}

hb_notify_supports_actions() {
    if [[ -z ${HB_NOTIFY_ACTIONS:-} ]]; then
        if notify-send --help 2>&1 | grep -q -- '--action'; then HB_NOTIFY_ACTIONS=1; else HB_NOTIFY_ACTIONS=0; fi
    fi
    [[ $HB_NOTIFY_ACTIONS == 1 ]]
}

hb_play_sound() {
    [[ $NOTIFY_SOUND == 1 ]] || return 0
    local f=/usr/share/sounds/freedesktop/stereo/message.oga
    if hb_has canberra-gtk-play; then canberra-gtk-play -i message >/dev/null 2>&1 &
    elif hb_has paplay && [[ -f $f ]]; then paplay "$f" >/dev/null 2>&1 &
    fi
}

# hb_notify TITLE BODY [REMINDER_TYPE]
# Bila notify-send mendukung --action, tombol Selesai/Tunda/Lewati
# langsung mencatat ke database lewat CLI.
hb_notify() {
    local title=$1 body=$2 type=${3:-}
    [[ $DESKTOP_NOTIFY == 1 ]] || return 0
    hb_play_sound
    if hb_has notify-send; then
        if [[ -n $type && $type != longwork && $type != focus_done ]] && hb_notify_supports_actions; then
            (
                local act tm=""
                hb_has timeout && tm="timeout 900"
                act=$($tm notify-send -a HydraBreak -i dialog-information -u normal \
                        --action=done="✔ Selesai" --action=snooze="⏰ Tunda ${SNOOZE_MIN}m" --action=skip="Lewati" \
                        --wait "$title" "$body" 2>/dev/null)
                case $act in
                    done)   HB_SOURCE=notify "$HB_BIN" done "$type" >/dev/null 2>&1 ;;
                    snooze) HB_SOURCE=notify "$HB_BIN" snooze "$type" >/dev/null 2>&1 ;;
                    skip)   HB_SOURCE=notify "$HB_BIN" skip "$type" >/dev/null 2>&1 ;;
                esac
            ) &
        else
            notify-send -a HydraBreak -i dialog-information "$title" "$body" 2>/dev/null || true
        fi
    elif [[ $(uname) == Darwin ]] && hb_has osascript; then
        # Mode pengembangan di macOS
        local t=${title//\"/\'} b=${body//\"/\'}
        osascript -e "display notification \"$b\" with title \"$t\"" >/dev/null 2>&1 || true
    else
        printf '\a[HydraBreak] %s — %s\n' "$title" "$body"
    fi
}

# ── Deteksi idle ──────────────────────────────────────────────────
# Mencetak detik sejak input terakhir (keyboard/mouse), atau -1 jika tidak diketahui.
# Hanya membaca DURASI idle dari desktop — tidak ada isi ketikan yang dibaca.
hb_idle_seconds() {
    if [[ -n ${HB_IDLE_OVERRIDE:-} ]]; then echo "$HB_IDLE_OVERRIDE"; return; fi
    [[ $IDLE_DETECTION == 1 ]] || { echo -1; return; }
    local v
    # 1) GNOME (X11 & Wayland) — Mutter IdleMonitor via D-Bus
    if hb_has gdbus; then
        v=$(gdbus call --session --dest org.gnome.Mutter.IdleMonitor \
              --object-path /org/gnome/Mutter/IdleMonitor/Core \
              --method org.gnome.Mutter.IdleMonitor.GetIdletime 2>/dev/null | tr -cd '0-9')
        if [[ -n $v ]]; then echo $((v / 1000)); return; fi
    fi
    # 2) X11 generik
    if hb_has xprintidle && [[ -n ${DISPLAY:-} ]]; then
        v=$(xprintidle 2>/dev/null)
        if hb_is_int "$v"; then echo $((v / 1000)); return; fi
    fi
    # 3) macOS (untuk pengembangan)
    if [[ $(uname) == Darwin ]] && hb_has ioreg; then
        v=$(ioreg -c IOHIDSystem 2>/dev/null | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}')
        if hb_is_int "$v"; then echo "$v"; return; fi
    fi
    echo -1
}

hb_idle_method() {
    if hb_has gdbus && gdbus call --session --dest org.gnome.Mutter.IdleMonitor \
        --object-path /org/gnome/Mutter/IdleMonitor/Core \
        --method org.gnome.Mutter.IdleMonitor.GetIdletime >/dev/null 2>&1; then echo "GNOME Mutter IdleMonitor (D-Bus)"
    elif hb_has xprintidle && [[ -n ${DISPLAY:-} ]] && xprintidle >/dev/null 2>&1; then echo "xprintidle (X11)"
    elif [[ $(uname) == Darwin ]]; then echo "ioreg HIDIdleTime (macOS)"
    else echo "tidak tersedia — waktu sesi dianggap aktif"; fi
}
