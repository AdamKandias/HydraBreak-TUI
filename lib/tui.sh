# shellcheck shell=bash
# HydraBreak — antarmuka TUI interaktif (bash murni + escape ANSI).

TUI_FLASH=""; TUI_FLASH_UNTIL=0
TUI_DATA_AT=0; TUI_COLS=80; TUI_ROWS=24; TUI_DIRTY=1

# ── Terminal ──────────────────────────────────────────────────────
tui_term_size() {
    local s; s=$(stty size 2>/dev/null)
    if [[ -n $s ]]; then TUI_ROWS=${s% *}; TUI_COLS=${s#* }
    else TUI_COLS=$(tput cols 2>/dev/null || echo 80); TUI_ROWS=$(tput lines 2>/dev/null || echo 24); fi
    (( TUI_COLS > 100 )) && TUI_COLS=100
}

tui_enter() {
    printf '\033[?1049h\033[?25l\033[H\033[2J'
    trap 'tui_leave; exit 0' INT TERM
    trap 'tui_leave' EXIT
    trap 'tui_term_size; TUI_DIRTY=1' WINCH
    tui_term_size
}
tui_leave() { printf '\033[0m\033[?25h\033[?1049l'; stty echo 2>/dev/null; }
tui_cursor() { if [[ $1 == on ]]; then printf '\033[?25h'; else printf '\033[?25l'; fi; }
tui_clear()  { printf '\033[H\033[2J'; }

# Baca satu tombol → KEY (UP DOWN LEFT RIGHT ENTER ESC BACKSPACE atau karakter)
# Return 1 bila timeout.
tui_key() {
    local k="" k2=""
    KEY=""
    IFS= read -rsn1 -t "${1:-1}" k || return 1
    if [[ $k == $'\033' ]]; then
        IFS= read -rsn2 -t 1 k2 2>/dev/null
        k+=$k2
    fi
    case $k in
        $'\033[A'|$'\033OA') KEY=UP ;;
        $'\033[B'|$'\033OB') KEY=DOWN ;;
        $'\033[C'|$'\033OC') KEY=RIGHT ;;
        $'\033[D'|$'\033OD') KEY=LEFT ;;
        $'\033') KEY=ESC ;;
        '') KEY=ENTER ;;
        $'\177'|$'\b') KEY=BACKSPACE ;;
        *) KEY=$k ;;
    esac
    return 0
}

# Tunggu tombol apa saja
tui_pause() {
    printf '\n  %s' "${C_DIM}Tekan tombol apa saja untuk kembali…${C_RESET}"
    while ! tui_key 60; do :; done
}

# tui_input "Label" [default] → INPUT
tui_input() {
    local label=$1 def=${2:-}
    tui_cursor on
    if [[ -n $def ]]; then printf '\n  %s %s: ' "$label" "${C_DIM}[$def]${C_RESET}"
    else printf '\n  %s: ' "$label"; fi
    IFS= read -r INPUT
    tui_cursor off
    [[ -z $INPUT ]] && INPUT=$def
}

tui_confirm() {
    printf '\n  %s %s ' "$1" "${C_DIM}(y/N)${C_RESET}"
    tui_key 120 || return 1
    [[ $KEY == y || $KEY == Y ]]
}

tui_flash() { TUI_FLASH=$1; TUI_FLASH_UNTIL=$(( $(hb_now) + ${2:-5} )); }

tui_hr() {
    local w=$((TUI_COLS - 2)) i out=""
    for ((i = 0; i < w; i++)); do out+="─"; done
    printf ' %s%s%s' "$C_DIM" "$out" "$C_RESET"
}

tui_title() {
    tui_clear
    printf '\n  %s%s%s\n' "$C_BOLD$C_CYAN" "$1" "$C_RESET"
    [[ -n ${2:-} ]] && printf '  %s%s%s\n' "$C_DIM" "$2" "$C_RESET"
    tui_hr; printf '\n'
}

# Tampilkan teks panjang
tui_pager() {
    local text=$1
    tui_cursor on
    if hb_has less; then
        printf '%s\n' "$text" | less -R "-PHydraBreak  ↑/↓ gulir · q kembali"
    else
        tui_clear; printf '%s\n' "$text"; tui_pause
    fi
    tui_cursor off
}

# ── Data dashboard (di-cache, disegarkan tiap 5 detik / setelah aksi) ─
tui_refresh_data() {
    local cur f
    D_NOW=$(hb_now)
    hb_config_load
    cur=$(hb_work_current)
    D_SESSION=0; D_START=0; D_ACTIVE=0
    if [[ -n $cur ]]; then
        D_SESSION=1
        IFS="$HB_SEP" read -r _ D_START D_ACTIVE <<< "$cur"
        D_START_HM=$(hb_sql "SELECT strftime('%H:%M', started_at) FROM work_sessions WHERE ended_at IS NULL ORDER BY id DESC LIMIT 1;")
    fi
    D_LAST_BREAK=$(hb_last_break_epoch)
    hb_summary_totals "$(hb_today)" "$(hb_today)"
    f=$(hb_focus_current)
    D_FOCUS_START=0; D_FOCUS_MIN=0
    if [[ -n $f ]]; then D_FOCUS_START=${f%%"$HB_SEP"*}; D_FOCUS_MIN=${f##*"$HB_SEP"}; fi
    hb_rs_load
    D_BASE=$(hb_reminder_base)
    D_DND=$(hb_dnd_until)
    D_DAEMON=0; hb_daemon_running && D_DAEMON=1
    D_APP_CUR=""; D_APPS=""
    if [[ $APP_TRACKING == 1 ]]; then
        D_APP_CUR=$(hb_state_get app_tracker); D_APP_CUR=${D_APP_CUR%%|*}
        D_APPS=$(hb_apps_top_line "$(hb_today)" 3)
    fi
    [[ $VISION_ENABLED == 1 ]] && hb_vision_load
    TUI_DATA_AT=$D_NOW
}

tui_reminder_cell() {
    local r=$1 now=$2 due
    if ! hb_reminder_enabled "$r"; then printf '%s' "${C_DIM}nonaktif${C_RESET}"; return; fi
    if (( ! D_DAEMON )); then printf '%s' "${C_RED}daemon mati${C_RESET}"; return; fi
    if [[ -z $D_BASE ]]; then
        if [[ $ONLY_DURING_WORK == 1 ]]; then printf '%s' "${C_DIM}menunggu kerja${C_RESET}"
        else printf '%s' "${C_DIM}belum aktif${C_RESET}"; fi
        return
    fi
    due=$(hb_reminder_due_in "$r" "$now" "$D_BASE")
    if (( due <= 0 )); then printf '%s' "${C_BOLD}${C_YELLOW}● SAATNYA${C_RESET}"
    else printf 'dlm %s' "$(hb_fmt_countdown "$due")"; fi
}

tui_activity_color() {
    case $1 in
        Air) printf '%s' "$C_BLUE" ;; Mata|Fokus) printf '%s' "$C_MAGENTA" ;;
        Gerak) printf '%s' "$C_GREEN" ;; Peregangan|Regang) printf '%s' "$C_YELLOW" ;;
        Postur) printf '%s' "$C_CYAN" ;; *) printf '%s' "$C_RESET" ;;
    esac
}

tui_row() {
    local color; color=$(tui_activity_color "$1")
    printf '   %s%-12s%s %-22s %s' "$color$C_BOLD" "$1" "$C_RESET" "$2" "$3"
}

tui_compact_row() {
    local color; color=$(tui_activity_color "$1")
    printf '   %s%-10s%s %-12s %s' "$color$C_BOLD" "$1" "$C_RESET" "$2" "$3"
}

tui_draw_dashboard_compact() {
    local now=$1 buf="" nl=$'\033[K\n' session="tidak aktif" st
    (( D_SESSION )) && session="$(hb_fmt_clock $((now - D_START)))"
    if (( D_DAEMON )); then st="${C_GREEN}● reminder aktif${C_RESET}"
    else st="${C_RED}● reminder mati — [D] mulai${C_RESET}"; fi

    buf+=$nl
    buf+="  ${BG_CYAN}${C_WHITE}${C_BOLD}  HYDRABREAK  ${C_RESET} ${C_CYAN}◆ WELLNESS CONTROL${C_RESET}$nl"
    buf+="  ${C_DIM}$(date '+%d/%m · %H:%M')${C_RESET}  $st  ${C_DIM}kerja $session${C_RESET}$nl"
    buf+="  ${C_CYAN}╭────────────────────────────────────╮${C_RESET}$nl"
    buf+="  ${C_CYAN}│${C_RESET} ${C_BOLD}HARI INI${C_RESET}  konsistensi ${C_LIME}$(hb_consistency)${C_RESET}$nl"
    buf+="  ${C_CYAN}├────────────────────────────────────┤${C_RESET}$nl"
    buf+="$(tui_compact_row 'Air' "${C_BOLD}$T_water_ml ml${C_RESET}" "$(tui_reminder_cell water "$now")")$nl"
    buf+="$(tui_compact_row 'Mata' "$(hb_ratio "$T_eye_done" "$T_eye_reminders")" "$(tui_reminder_cell eye "$now")")$nl"
    buf+="$(tui_compact_row 'Gerak' "$(hb_ratio "$T_move_done" "$T_move_reminders")" "$(tui_reminder_cell move "$now")")$nl"
    buf+="$(tui_compact_row 'Regang' "$(hb_ratio "$T_stretch_done" "$T_stretch_reminders")" "$(tui_reminder_cell stretch "$now")")$nl"
    buf+="$(tui_compact_row 'Postur' "$(hb_ratio "$T_posture_done" "$T_posture_reminders")" "$(tui_reminder_cell posture "$now")")$nl"
    (( D_FOCUS_START > 0 )) && buf+="   ${C_MAGENTA}${C_BOLD}Fokus${C_RESET}      $(hb_fmt_countdown $((D_FOCUS_START + D_FOCUS_MIN * 60 - now))) tersisa$nl"
    buf+="  ${C_CYAN}╰────────────────────────────────────╯${C_RESET}$nl"
    buf+="  ${C_BOLD}${C_CYAN}AKSI CEPAT${C_RESET}  ${C_BLUE}[w] Minum${C_RESET} ${C_MAGENTA}[e] Mata${C_RESET} ${C_GREEN}[m] Gerak${C_RESET}$nl"
    buf+="  ${C_BOLD}${C_MAGENTA}SESI${C_RESET}       [k] Kerja ${C_MAGENTA}[f] Fokus${C_RESET} [b] Napas$nl"
    buf+="  ${C_BOLD}${C_DIM}MENU${C_RESET}       ${C_CYAN}[c] Atur${C_RESET}  [?] Bantu [q] Keluar$nl"
    if [[ -n $TUI_FLASH ]] && (( now <= TUI_FLASH_UNTIL )); then buf+="$nl  ${C_GREEN}$TUI_FLASH${C_RESET}$nl"; fi
    printf '\033[H%s\033[J' "$buf"
}

tui_draw_dashboard() {
    local now buf="" nl=$'\033[K\n' since lim p bw dt rem
    now=$(hb_now)
    if (( TUI_COLS < 40 || TUI_ROWS < 15 )); then
        printf '\033[H\033[2J\n  %sTerminal terlalu kecil%s\n  Butuh minimal 40 × 15. Saat ini %s × %s.\n' "$C_BOLD$C_RED" "$C_RESET" "$TUI_COLS" "$TUI_ROWS"
        return
    fi
    if (( TUI_COLS < 72 || TUI_ROWS < 26 )); then
        tui_draw_dashboard_compact "$now"
        return
    fi
    bw=$(( TUI_COLS > 84 ? 20 : 14 ))
    dt=$(hb_fmt_date_long "$(hb_today)")
    local hello="HydraBreak"
    [[ -n $USER_NAME ]] && hello="HydraBreak · Hai, $USER_NAME"

    buf+=$nl
    buf+="  ${BG_CYAN}${C_WHITE}${C_BOLD}  💧 $hello  ${C_RESET} ${C_CYAN}◆ WELLNESS CONTROL CENTER${C_RESET}$nl"
    buf+="  ${C_DIM}$dt · $(date +%H:%M:%S)${C_RESET}  ${C_MAGENTA}DRINK / MOVE / REST / REPEAT${C_RESET}$nl"
    buf+="  ${C_CYAN}╭─ SESSION ─────────────────────────────────────────────────╮${C_RESET}$nl"

    # Sesi kerja
    if (( D_SESSION )); then
        local act=""
        (( D_ACTIVE > 0 )) && act=" · aktif ±$(hb_fmt_dur "$D_ACTIVE")"
        buf+="   ${C_GREEN}●${C_RESET} Berjalan sejak $D_START_HM · durasi ${C_BOLD}$(hb_fmt_clock $((now - D_START)))${C_RESET}$act$nl"
        if [[ $LONGWORK_ENABLED == 1 ]]; then
            since=$(( now - (D_LAST_BREAK > D_START ? D_LAST_BREAK : D_START) ))
            lim=$((LONGWORK_WARN_MIN * 60)); p=$(hb_pct "$since" "$lim")
            local col=$C_GREEN overdue=""; (( p >= 70 )) && col=$C_YELLOW; (( p >= 100 )) && col=$C_RED
            (( since > lim )) && overdue=" · lewat $(hb_fmt_dur $((since - lim)))"
            buf+="   Sejak jeda ${C_BOLD}$(hb_fmt_dur "$since")${C_RESET}  $col$(hb_bar "$p" "$bw")$C_RESET ${C_DIM}batas ${LONGWORK_WARN_MIN}m$overdue${C_RESET}$nl"
        fi
    else
        buf+="   ${C_DIM}○ Tidak ada sesi kerja aktif.${C_RESET} Tekan ${C_BOLD}[k]${C_RESET} untuk mulai"
        [[ $AUTO_WORK_SESSION == 1 && $D_DAEMON == 1 ]] && buf+=" ${C_DIM}(atau otomatis saat ada aktivitas)${C_RESET}"
        buf+=$nl
    fi
    if (( D_FOCUS_START > 0 )); then
        rem=$(( D_FOCUS_START + D_FOCUS_MIN * 60 - now ))
        p=$(hb_pct $(( D_FOCUS_MIN * 60 - rem )) $(( D_FOCUS_MIN * 60 )))
        buf+="   ${C_MAGENTA}🎯 Fokus${C_RESET}  sisa ${C_BOLD}$(hb_fmt_countdown "$rem")${C_RESET} dari ${D_FOCUS_MIN}m  ${C_MAGENTA}$(hb_bar "$p" "$bw")${C_RESET}$nl"
    fi
    buf+="  ${C_CYAN}╰────────────────────────────────────────────────────────────╯${C_RESET}$nl"
    buf+=$nl

    # Hari ini
    buf+="  ${C_MAGENTA}╭─ TODAY'S SIGNALS ────────────────────────────────────────╮${C_RESET}$nl"
    buf+="  ${C_MAGENTA}│${C_RESET} ${C_BOLD}HARI INI${C_RESET}  kerja ${C_WHITE}$(hb_fmt_dur "$T_work_sec")${C_RESET} · konsistensi ${C_LIME}${C_BOLD}$(hb_consistency)${C_RESET}$nl"
    buf+="  ${C_MAGENTA}├────────────────────────────────────────────────────────────┤${C_RESET}$nl"
    local wtxt
    if (( WATER_DAILY_GOAL_ML > 0 )); then
        p=$(hb_pct "$T_water_ml" "$WATER_DAILY_GOAL_ML")
        wtxt="${C_BLUE}$(hb_bar "$p" "$bw")${C_RESET} $T_water_ml/$WATER_DAILY_GOAL_ML ml"
    else wtxt="$T_water_ml ml"; fi
    buf+="$(tui_row 'Air' "$wtxt · ${T_water_count}x" "$(tui_reminder_cell water "$now")")$nl"
    buf+="$(tui_row 'Mata' "$(hb_ratio "$T_eye_done" "$T_eye_reminders")" "$(tui_reminder_cell eye "$now")")$nl"
    buf+="$(tui_row 'Gerak' "$(hb_ratio "$T_move_done" "$T_move_reminders")" "$(tui_reminder_cell move "$now")")$nl"
    buf+="$(tui_row 'Peregangan' "$(hb_ratio "$T_stretch_done" "$T_stretch_reminders")" "$(tui_reminder_cell stretch "$now")")$nl"
    buf+="$(tui_row 'Postur' "$(hb_ratio "$T_posture_done" "$T_posture_reminders")" "$(tui_reminder_cell posture "$now")")$nl"
    buf+="$(tui_row 'Fokus' "$T_focus_done sesi · $(hb_fmt_dur "$T_focus_sec")" "")$nl"
    [[ -n $T_energy_avg ]] && buf+="$(tui_row 'Energi' "$T_energy_avg / 5" "")$nl"
    if [[ $APP_TRACKING == 1 ]]; then
        local acur="${D_APP_CUR:-—}"
        (( D_DAEMON )) || acur="(daemon mati)"
        buf+="$(tui_row 'Aplikasi' "▶ ${acur:0:20}" "${C_DIM}${D_APPS:0:40}${C_RESET}")$nl"
    fi
    [[ $VISION_ENABLED == 1 ]] && buf+="$(tui_row 'Kamera' "$(tui_vision_cell)" "$(tui_vision_posture_cell)")$nl"
    buf+="  ${C_MAGENTA}╰────────────────────────────────────────────────────────────╯${C_RESET}$nl"

    # Status
    local st=""
    if (( D_DAEMON )); then st+="${BG_CYAN}${C_WHITE}${C_BOLD} ● REMINDER ON ${C_RESET}"
    else st+="${BG_RED}${C_WHITE}${C_BOLD} ● REMINDER OFF ${C_RESET} ${C_DIM}tekan [D]${C_RESET}"; fi
    if hb_tg_ready; then st+="  ${C_GREEN}${C_BOLD}● TELEGRAM${C_RESET}"; else st+="  ${C_DIM}○ TELEGRAM${C_RESET}"; fi
    (( D_DND > now )) && st+="  ${C_YELLOW}🔕 DND s/d $(hb_sql "SELECT strftime('%H:%M',$D_DND,'unixepoch','localtime');")${C_RESET}"
    hb_in_quiet_hours && st+="  ${C_DIM}🌙 jam tenang${C_RESET}"
    buf+="  $st$nl"
    buf+="  ${C_DIM}──────────────────────────────────────────────────────────────${C_RESET}$nl"

    # Menu
    buf+="  ${C_BOLD}${C_CYAN}AKSI CEPAT${C_RESET}  ${C_BLUE}[w] Minum${C_RESET}  ${C_MAGENTA}[e] Mata${C_RESET}  ${C_GREEN}[m] Gerak${C_RESET}  ${C_YELLOW}[s] Regang${C_RESET}  ${C_CYAN}[p] Postur${C_RESET}  [b] Napas$nl"
    buf+="  ${C_BOLD}${C_MAGENTA}SESI${C_RESET}       [k] Kerja  ${C_MAGENTA}[f] Fokus${C_RESET}  [n] Energi  ${C_YELLOW}[d] DND${C_RESET}  [z] Tunda$nl"
    buf+="  ${C_BOLD}${C_DIM}LAINNYA${C_RESET}     [a] Aplikasi [l] Linimasa [v] Kamera [r] Laporan [x] Ekspor [t] Telegram ${C_CYAN}[c] Atur${C_RESET} [?] [q]$nl"
    if [[ -n $TUI_FLASH ]] && (( now <= TUI_FLASH_UNTIL )); then
        buf+="$nl  ${C_BOLD}${C_GREEN}$TUI_FLASH${C_RESET}$nl"
    fi
    printf '\033[H%s\033[J' "$buf"
}

# ── Layar terpandu ────────────────────────────────────────────────
# tui_countdown JUDUL DETIK BARIS... → 0 selesai, 1 batal. TUI_ELAPSED = detik berjalan
tui_countdown() {
    local title=$1 total=$2; shift 2
    local start now left p i lines=("$@") tip=0
    start=$(hb_now); TUI_ELAPSED=0
    while :; do
        now=$(hb_now); TUI_ELAPSED=$((now - start)); left=$((total - TUI_ELAPSED))
        (( left <= 0 )) && { TUI_ELAPSED=$total; printf '\a'; return 0; }
        p=$(hb_pct "$TUI_ELAPSED" "$total")
        tui_clear
        printf '\n\n  %s%s%s\n\n' "$C_BOLD$C_CYAN" "$title" "$C_RESET"
        if (( ${#lines[@]} > 0 )); then
            tip=$(( (TUI_ELAPSED / 20) % ${#lines[@]} ))
            printf '  %s\n\n' "${lines[$tip]}"
        fi
        printf '      %s%s%s\n\n' "$C_BOLD" "$(hb_fmt_countdown "$left")" "$C_RESET"
        printf '  %s%s%s %d%%\n\n' "$C_GREEN" "$(hb_bar "$p" 30)" "$C_RESET" "$p"
        printf '  %s\n' "${C_DIM}[Enter] selesai lebih awal · [q] batal${C_RESET}"
        if tui_key 1; then
            case $KEY in
                ENTER) return 0 ;;
                q|Q|ESC) return 1 ;;
            esac
        fi
    done
}

tui_eye_break() {
    if tui_countdown "👁  Jeda mata 20-20-20" "$EYE_DURATION_SEC" \
        "Lihat objek sejauh ±6 meter (20 kaki) — jendela, ujung ruangan, atau langit. Kedipkan mata perlahan."; then
        HB_SOURCE=tui hb_mark_done eye "" "" "$TUI_ELAPSED"
        tui_flash "✔ Jeda mata tercatat. Mata kamu berterima kasih."
    else
        tui_clear; printf '\n'
        if tui_confirm "Tandai pengingat mata sebagai dilewati?"; then HB_SOURCE=tui hb_mark_skip eye; tui_flash "⏭ Jeda mata dilewati."; fi
    fi
}

tui_move_break() {
    if tui_countdown "🚶  Berdiri & bergerak (${MOVE_DURATION_MIN} menit)" $((MOVE_DURATION_MIN * 60)) \
        "Berdiri dan jalan ringan — ke dapur, isi ulang botol minum." \
        "Naik-turun tangga atau jalan di tempat." \
        "Ayunkan lengan, putar bahu, tarik napas dalam." \
        "Sambil berdiri, lihat ke luar jendela (bonus jeda mata)."; then
        HB_SOURCE=tui hb_mark_done move "" "" "$TUI_ELAPSED"
        tui_flash "✔ Jeda gerak tercatat ($(hb_fmt_dur "$TUI_ELAPSED"))."
    elif (( TUI_ELAPSED >= 30 )); then
        HB_SOURCE=tui hb_mark_done move "dihentikan lebih awal" "" "$TUI_ELAPSED"
        tui_flash "✔ Jeda gerak $(hb_fmt_dur "$TUI_ELAPSED") tercatat."
    fi
}

tui_stretch() {
    local steps=(
        "Leher|Miringkan kepala ke kanan, tahan, lalu ke kiri. Perlahan, jangan dipaksa."
        "Chin tuck|Tarik dagu lurus ke belakang (seperti membuat 'double chin'), tahan 5 detik, ulangi."
        "Bahu|Putar bahu ke belakang 10 kali, lalu ke depan 10 kali."
        "Pergelangan|Luruskan lengan, tarik jari ke belakang dengan tangan lain. Ganti sisi."
        "Punggung atas|Tautkan jari, dorong tangan ke depan sambil membulatkan punggung."
        "Badan samping|Angkat tangan ke atas, condongkan badan ke kanan lalu ke kiri."
    )
    local i n=${#steps[@]} done=0 name desc
    for ((i = 0; i < n; i++)); do
        name=${steps[$i]%%|*}; desc=${steps[$i]#*|}
        if tui_countdown "🤸  Peregangan $((i + 1))/$n — $name" 20 "$desc"; then
            done=$((done + 1))
        else
            break
        fi
    done
    if (( done * 2 >= n )); then
        HB_SOURCE=tui hb_mark_done stretch "$done/$n gerakan"
        tui_flash "✔ Peregangan tercatat ($done/$n gerakan)."
    elif (( done > 0 )); then
        tui_flash "Peregangan baru $done/$n gerakan — belum dicatat (minimal setengah)."
    fi
}

tui_posture() {
    local items=(
        "Punggung tersangga sandaran kursi dengan nyaman?|Geser duduk ke belakang; pakai bantal kecil di punggung bawah bila perlu."
        "Bahu rileks, siku dekat badan (±90°)?|Turunkan bahu, dekatkan keyboard & mouse."
        "Pergelangan tangan lurus/netral saat mengetik?|Hindari menekuk pergelangan ke atas; turunkan keyboard."
        "Kaki menapak lantai atau footrest?|Atur tinggi kursi atau gunakan pijakan kaki."
        "Atas layar setinggi/di bawah mata, jarak ±1 lengan?|Naikkan laptop (stand/buku) dan pakai keyboard eksternal."
    )
    local i ok=0 n=${#items[@]} fixes=() q tip
    for ((i = 0; i < n; i++)); do
        q=${items[$i]%%|*}; tip=${items[$i]#*|}
        tui_title "🪑  Cek postur & ergonomi ($((i + 1))/$n)" "Berdasarkan panduan OSHA Computer Workstations"
        printf '\n  %s%s%s\n\n  %s\n' "$C_BOLD" "$q" "$C_RESET" "${C_DIM}[y] ya · [n] belum · [q] batal${C_RESET}"
        while tui_key 120 || return; do
            case $KEY in
                y|Y) ok=$((ok + 1)); break ;;
                n|N) fixes+=("$tip"); break ;;
                q|Q|ESC) return ;;
            esac
        done
    done
    HB_SOURCE=tui hb_mark_done posture "$ok/$n poin OK"
    tui_title "🪑  Hasil cek postur" "$ok dari $n poin sudah baik"
    if (( ${#fixes[@]} > 0 )); then
        printf '\n  Saran perbaikan:\n'
        for tip in "${fixes[@]}"; do printf '   • %s\n' "$tip"; done
    else
        printf '\n  %sMantap! Posisi kerjamu sudah ergonomis.%s\n' "$C_GREEN" "$C_RESET"
    fi
    printf '\n  %s\n' "${C_DIM}Tips: postur terbaik adalah postur berikutnya — tetap ganti posisi secara berkala.${C_RESET}"
    tui_pause
    tui_flash "✔ Cek postur tercatat ($ok/$n)."
}

tui_breathing() {
    local cycles=6 c ph sec i w label start=$(hb_now)
    for ((c = 1; c <= cycles; c++)); do
        for ph in in out; do
            if [[ $ph == in ]]; then sec=4; label="Tarik napas perlahan lewat hidung…"
            else sec=6; label="Hembuskan perlahan lewat mulut…"; fi
            for ((i = 1; i <= sec; i++)); do
                if [[ $ph == in ]]; then w=$(( i * 30 / sec )); else w=$(( (sec - i) * 30 / sec )); fi
                tui_clear
                printf '\n\n  %s🧘  Jeda mindful — napas perlahan (%d/%d)%s\n\n' "$C_BOLD$C_CYAN" "$c" "$cycles" "$C_RESET"
                printf '  %s\n\n' "$label"
                printf '  %s%s%s\n\n' "$C_CYAN" "$(hb_bar $(( w * 100 / 30 )) 30)" "$C_RESET"
                printf '  %s\n' "${C_DIM}[q] berhenti${C_RESET}"
                if tui_key 1 && [[ $KEY == q || $KEY == Q || $KEY == ESC ]]; then
                    local el=$(( $(hb_now) - start ))
                    if (( el >= 20 )); then HB_SOURCE=tui hb_mark_done break "napas" "" "$el"; tui_flash "✔ Jeda mindful tercatat."; fi
                    return
                fi
            done
        done
    done
    HB_SOURCE=tui hb_mark_done break "napas perlahan" "" $(( $(hb_now) - start ))
    tui_flash "✔ Jeda mindful 1 menit tercatat. Rileks!"
}

tui_water() {
    tui_title "💧  Catat minum" "Hari ini: $(hb_water_line "$T_water_ml" "$T_water_count" "$WATER_DAILY_GOAL_ML")"
    printf '\n  [1] 150 ml   [2] 250 ml   [3] 350 ml   [4] 500 ml   [5] jumlah lain\n'
    printf '  [Enter] %s ml (default)   [q] batal\n' "$WATER_DEFAULT_ML"
    local ml=""
    while tui_key 120 || return; do
        case $KEY in
            1) ml=150 ;; 2) ml=250 ;; 3) ml=350 ;; 4) ml=500 ;;
            ENTER) ml=$WATER_DEFAULT_ML ;;
            5) tui_input "Jumlah (ml)"; ml=$INPUT ;;
            q|Q|ESC) return ;;
            *) continue ;;
        esac
        break
    done
    if hb_is_int "$ml" && (( ml > 0 && ml <= 5000 )); then
        HB_SOURCE=tui hb_mark_done water "" "$ml"
        tui_flash "💧 $ml ml tercatat."
    else
        tui_flash "Jumlah tidak valid: $ml"
    fi
}

tui_work_toggle() {
    tui_clear
    if (( D_SESSION )); then
        printf '\n  Sesi kerja berjalan %s.\n' "$(hb_fmt_clock $(( $(hb_now) - D_START )))"
        if tui_confirm "Akhiri sesi kerja sekarang?"; then
            HB_SOURCE=tui hb_work_stop && tui_flash "⏹ Sesi kerja diakhiri."
        fi
    else
        HB_SOURCE=tui hb_work_start && tui_flash "⏱ Sesi kerja dimulai. Pengingat aktif."
    fi
}

tui_focus() {
    tui_title "🎯  Sesi fokus" "Kerja fokus, lalu jeda ${FOCUS_BREAK_MIN} menit"
    if (( D_FOCUS_START > 0 )); then
        printf '\n  Sesi fokus berjalan, sisa %s.\n' "$(hb_fmt_countdown $(( D_FOCUS_START + D_FOCUS_MIN * 60 - $(hb_now) )))"
        if tui_confirm "Hentikan sesi fokus?"; then
            HB_SOURCE=tui hb_focus_finish stop && tui_flash "⏹ Sesi fokus dihentikan (tercatat sebagai interrupted)."
        fi
        return
    fi
    printf '\n  [1] 25 menit   [2] 50 menit   [3] 90 menit   [4] durasi lain   [Enter] %s menit   [q] batal\n' "$FOCUS_DURATION_MIN"
    local m=""
    while tui_key 120 || return; do
        case $KEY in
            1) m=25 ;; 2) m=50 ;; 3) m=90 ;; ENTER) m=$FOCUS_DURATION_MIN ;;
            4) tui_input "Durasi (menit)"; m=$INPUT ;;
            q|Q|ESC) return ;; *) continue ;;
        esac
        break
    done
    if hb_is_int "$m" && (( m >= 1 && m <= 600 )); then
        (( D_SESSION )) || HB_SOURCE=tui hb_work_start
        HB_SOURCE=tui hb_focus_start "$m" && tui_flash "🎯 Fokus $m menit dimulai. Semangat!"
    else
        tui_flash "Durasi tidak valid."
    fi
}

tui_mood() {
    tui_title "⚡  Catat energi & fokus" "Penilaian subjektif kamu sendiri — bukan pengukuran medis"
    printf '\n  [1] sangat lelah  [2] lelah  [3] biasa  [4] segar  [5] sangat segar   [q] batal\n'
    while tui_key 120 || return; do
        case $KEY in
            [1-5]) local v=$KEY; tui_input "Catatan (opsional)"; HB_SOURCE=tui hb_log_mood "$v" "$INPUT"
                   tui_flash "⚡ Energi $v/5 tercatat."; return ;;
            q|Q|ESC) return ;;
        esac
    done
}

tui_dnd() {
    tui_title "🔕  Jangan ganggu" "Menunda semua pengingat (mis. saat rapat/presentasi)"
    printf '\n  [1] 30 menit  [2] 60 menit  [3] 2 jam  [0] matikan  [q] batal\n'
    while tui_key 120 || return; do
        case $KEY in
            1) hb_dnd_set 30 ;; 2) hb_dnd_set 60 ;; 3) hb_dnd_set 120 ;;
            0) hb_dnd_set off; tui_flash "🔔 Jangan ganggu dimatikan."; return ;;
            q|Q|ESC) return ;; *) continue ;;
        esac
        tui_flash "🔕 Jangan ganggu aktif."; return
    done
}

tui_snooze() {
    tui_title "⏰  Tunda / lewati pengingat"
    local i=1 r list=()
    for r in eye water move stretch posture; do
        hb_reminder_enabled "$r" || continue
        list+=("$r"); printf '  [%d] %s\n' "$i" "$(hb_type_label "$r")"; i=$((i + 1))
    done
    printf '\n  Pilih nomor (q batal): '
    tui_key 120 || return
    [[ $KEY =~ ^[1-9]$ ]] && (( KEY <= ${#list[@]} )) || return
    r=${list[$((KEY - 1))]}
    printf '%s\n\n  [t] tunda %s menit  ·  [l] lewati\n' "$KEY" "$SNOOZE_MIN"
    tui_key 120 || return
    case $KEY in
        t|T) HB_SOURCE=tui hb_mark_snooze "$r"; tui_flash "⏰ $(hb_type_label "$r") ditunda $SNOOZE_MIN menit." ;;
        l|L) HB_SOURCE=tui hb_mark_skip "$r"; tui_flash "⏭ $(hb_type_label "$r") dilewati." ;;
    esac
}

tui_report_menu() {
    tui_title "📊  Laporan"
    printf '  [1] Hari ini\n  [2] Kemarin\n  [3] 7 hari terakhir\n  [4] Bulan ini\n  [5] Tanggal tertentu\n  [6] Rentang tanggal\n  [q] Kembali\n'
    tui_key 120 || return
    local out=""
    case $KEY in
        1) out=$(hb_report daily) ;;
        2) out=$(hb_report yesterday) ;;
        3) out=$(hb_report weekly) ;;
        4) out=$(hb_report monthly) ;;
        5) tui_input "Tanggal (YYYY-MM-DD)" "$(hb_today)"; out=$(hb_report daily "$INPUT" 2>&1) ;;
        6) tui_input "Dari (YYYY-MM-DD)" "$(hb_date_add "$(hb_today)" '-13 days')"; local a=$INPUT
           tui_input "Sampai (YYYY-MM-DD)" "$(hb_today)"; out=$(hb_report range "$a" "$INPUT" 2>&1) ;;
        *) return ;;
    esac
    tui_pager "$out"
}

tui_export_menu() {
    tui_title "📦  Ekspor data" "Folder: $HB_EXPORT_DIR"
    printf '  Periode:\n  [1] Harian (hari ini)\n  [2] Mingguan (7 hari)\n  [3] Bulanan (bulan ini)\n  [4] Rentang tanggal\n  [q] Kembali\n'
    tui_key 120 || return
    local p a="" b=""
    case $KEY in
        1) p=daily ;; 2) p=weekly ;; 3) p=monthly ;;
        4) p=range; tui_input "Dari (YYYY-MM-DD)" "$(hb_date_add "$(hb_today)" '-29 days')"; a=$INPUT
           tui_input "Sampai (YYYY-MM-DD)" "$(hb_today)"; b=$INPUT ;;
        *) return ;;
    esac
    printf '\n  Format: [1] Excel (.xlsx)  [2] JSON  [3] Markdown  [Enter] semua (%s)\n' "$EXPORT_FORMATS"
    tui_key 120 || return
    local fmt=""
    case $KEY in 1) fmt=xlsx ;; 2) fmt=json ;; 3) fmt=md ;; *) fmt="" ;; esac
    local files
    files=$(hb_export "$p" "$fmt" "$a" "$b" 2>&1)
    tui_title "📦  Ekspor selesai"
    printf '%s\n' "$files" | sed 's/^/   /'
    if hb_tg_configured && [[ $files != *✘* ]]; then
        if tui_confirm "Kirim file ke Telegram?"; then
            local f n=0
            while IFS= read -r f; do [[ -f $f ]] && hb_tg_send_doc "$f" && n=$((n + 1)); done <<< "$files"
            tui_flash "📨 $n file terkirim ke Telegram."
            return
        fi
    fi
    tui_pause
}

tui_telegram_menu() {
    while :; do
        hb_config_load
        local tok="(belum diisi)"
        [[ -n $TELEGRAM_BOT_TOKEN ]] && tok="${TELEGRAM_BOT_TOKEN:0:6}…${TELEGRAM_BOT_TOKEN: -4}"
        tui_title "📨  Telegram" "Laporan otomatis & perintah bot (/today /week /export …)"
        printf '   Status       : %s\n' "$([[ $TELEGRAM_ENABLED == 1 ]] && echo "${C_GREEN}aktif${C_RESET}" || echo "${C_DIM}nonaktif${C_RESET}")"
        printf '   Token bot    : %s\n' "$tok"
        printf '   Chat ID      : %s\n' "${TELEGRAM_CHAT_ID:-(belum diisi)}"
        printf '   Pengingat TG : %s\n' "$([[ $TELEGRAM_REMINDERS == 1 ]] && echo ya || echo tidak)"
        printf '   Laporan      : harian %s · mingguan hari-%s %s\n\n' "$REPORT_TIME" "$WEEKLY_REPORT_DAY" "$WEEKLY_REPORT_TIME"
        printf '  [1] Isi token bot (dari @BotFather)\n  [2] Deteksi chat ID otomatis\n  [3] Isi chat ID manual\n'
        printf '  [4] Aktifkan/nonaktifkan Telegram\n  [5] Aktifkan/nonaktifkan pengingat via Telegram\n'
        printf '  [6] Kirim pesan uji\n  [7] Kirim laporan harian sekarang\n  [8] Kirim laporan mingguan sekarang\n  [q] Kembali\n'
        tui_key 300 || return
        case $KEY in
            1) tui_input "Token bot"; [[ -n $INPUT ]] && hb_config_set TELEGRAM_BOT_TOKEN "$INPUT" ;;
            2) tui_clear; printf '\n  Kirim /start ke bot kamu di Telegram terlebih dahulu.\n\n'
               local out; out=$(hb_tg_chatid 2>&1); printf '%s\n' "$out" | sed 's/^/  /'
               local first; first=$(printf '%s\n' "$out" | awk -F'\t' '/^-?[0-9]+\t/{print $1; exit}')
               if [[ -n $first ]] && tui_confirm "Pakai chat ID $first?"; then
                   hb_config_set TELEGRAM_CHAT_ID "$first"; hb_config_set TELEGRAM_ENABLED 1
               else tui_pause; fi ;;
            3) tui_input "Chat ID (pisahkan koma bila lebih dari satu)" "$TELEGRAM_CHAT_ID"; hb_config_set TELEGRAM_CHAT_ID "$INPUT" ;;
            4) hb_config_set TELEGRAM_ENABLED $(( TELEGRAM_ENABLED == 1 ? 0 : 1 )) ;;
            5) hb_config_set TELEGRAM_REMINDERS $(( TELEGRAM_REMINDERS == 1 ? 0 : 1 )) ;;
            6) tui_clear; if hb_tg_send "✅ HydraBreak terhubung! Ketik /help untuk daftar perintah." 2>&1; then printf '\n  %sTerkirim.%s\n' "$C_GREEN" "$C_RESET"; fi; tui_pause ;;
            7) tui_clear; printf '\n  Mengirim…\n'; hb_tg_send_report daily && printf '  %sTerkirim.%s\n' "$C_GREEN" "$C_RESET"; tui_pause ;;
            8) tui_clear; printf '\n  Mengirim…\n'; hb_tg_send_report weekly && printf '  %sTerkirim.%s\n' "$C_GREEN" "$C_RESET"; tui_pause ;;
            q|Q|ESC) return ;;
        esac
    done
}

# KEY|tipe|label  (tipe: bool int time text secret dow formats)
TUI_SETTINGS=(
    "USER_NAME|text|Nama panggilan"
    "ONLY_DURING_WORK|bool|Pengingat hanya saat sesi kerja"
    "SNOOZE_MIN|int|Durasi tunda (menit)"
    "QUIET_HOURS_START|time|Jam tenang mulai (kosong=mati)"
    "QUIET_HOURS_END|time|Jam tenang selesai"
    "WATER_ENABLED|bool|Pengingat minum"
    "WATER_INTERVAL_MIN|int|  Interval minum (menit)"
    "WATER_DEFAULT_ML|int|  Volume default (ml)"
    "WATER_DAILY_GOAL_ML|int|  Target harian (ml, 0=tanpa)"
    "EYE_ENABLED|bool|Pengingat mata 20-20-20"
    "EYE_INTERVAL_MIN|int|  Interval mata (menit)"
    "EYE_DURATION_SEC|int|  Durasi lihat jauh (detik)"
    "MOVE_ENABLED|bool|Pengingat gerak"
    "MOVE_INTERVAL_MIN|int|  Interval gerak (menit)"
    "MOVE_DURATION_MIN|int|  Durasi jeda gerak (menit)"
    "STRETCH_ENABLED|bool|Pengingat peregangan"
    "STRETCH_INTERVAL_MIN|int|  Interval peregangan (menit)"
    "POSTURE_ENABLED|bool|Pengingat postur"
    "POSTURE_INTERVAL_MIN|int|  Interval postur (menit)"
    "LONGWORK_ENABLED|bool|Peringatan kerja lama"
    "LONGWORK_WARN_MIN|int|  Batas tanpa jeda (menit)"
    "FOCUS_DURATION_MIN|int|Durasi fokus default (menit)"
    "FOCUS_BREAK_MIN|int|Jeda setelah fokus (menit)"
    "IDLE_DETECTION|bool|Deteksi idle"
    "IDLE_THRESHOLD_MIN|int|  Dianggap idle setelah (menit)"
    "IDLE_BREAK_MIN|int|  Jeda alami minimal (menit)"
    "AUTO_WORK_SESSION|bool|  Sesi kerja otomatis"
    "AUTO_STOP_IDLE_MIN|int|  Akhiri sesi setelah idle (menit)"
    "DESKTOP_NOTIFY|bool|Notifikasi desktop"
    "NOTIFY_SOUND|bool|  Bunyi notifikasi"
    "DAILY_REPORT_ENABLED|bool|Laporan harian otomatis"
    "REPORT_TIME|time|  Jam laporan harian"
    "WEEKLY_REPORT_ENABLED|bool|Laporan mingguan otomatis"
    "WEEKLY_REPORT_DAY|dow|  Hari (1=Sen … 7=Min)"
    "WEEKLY_REPORT_TIME|time|  Jam laporan mingguan"
    "MONTHLY_REPORT_ENABLED|bool|Laporan bulanan (tgl 1)"
    "MONTHLY_REPORT_TIME|time|  Jam laporan bulanan"
    "REPORT_ATTACH_EXPORT|bool|Lampirkan file ekspor"
    "EXPORT_FORMATS|formats|Format ekspor default"
    "APP_TRACKING|bool|Log aplikasi"
    "APP_TRACK_TITLES|bool|  Catat judul jendela"
    "APP_TRACK_EXCLUDE|text|  Aplikasi dikecualikan (koma)"
    "DEVICE_LOG|bool|Log perangkat (USB, jaringan, …)"
    "VISION_ENABLED|bool|Pemantauan kamera"
    "VISION_FPS|int|  Frame/detik dianalisis"
    "VISION_BLINK|bool|  Deteksi kedipan"
    "VISION_POSTURE|bool|  Deteksi postur"
    "VISION_AUTO_EYE_BREAK|bool|  Jeda mata otomatis"
    "VISION_MIN_DISTANCE_CM|int|  Jarak minimal (cm)"
    "VISION_POSTURE_SEC|int|  Postur buruk → peringatan (dtk)"
    "VISION_MIN_BLINK_PER_MIN|int|  Kedipan minimal / menit"
    "VISION_ALERT_COOLDOWN_MIN|int|  Jeda antar-peringatan (mnt)"
    "VISION_PAUSE_APPS|text|  Jeda saat app ini terbuka"
    "EXPORT_DIR|text|Folder ekspor (kosong=default)"
)

tui_settings() {
    local sel=0 top=0 n=${#TUI_SETTINGS[@]} vis i key type label val msg=""
    while :; do
        hb_config_load
        tui_term_size
        vis=$(( TUI_ROWS - 8 )); (( vis < 5 )) && vis=5
        local label_w=$((TUI_COLS - 18)); (( label_w > 34 )) && label_w=34; (( label_w < 16 )) && label_w=16
        (( sel < top )) && top=$sel
        (( sel >= top + vis )) && top=$(( sel - vis + 1 ))
        tui_title "⚙  Pengaturan $((sel + 1))/$n" "↑/↓ pilih · Enter ubah · Spasi toggle · q kembali"
        for ((i = top; i < n && i < top + vis; i++)); do
            IFS='|' read -r key type label <<< "${TUI_SETTINGS[$i]}"
            eval "val=\${$key}"
            case $type in
                bool) [[ $val == 1 ]] && val="${C_GREEN}ya${C_RESET}" || val="${C_DIM}tidak${C_RESET}" ;;
                *) [[ -z $val ]] && val="${C_DIM}—${C_RESET}" ;;
            esac
            if (( i == sel )); then printf ' %s▶ %-*.*s%s %s\033[K\n' "$C_BOLD$C_CYAN" "$label_w" "$label_w" "$label" "$C_RESET" "$val"
            else printf '   %-*.*s %s\033[K\n' "$label_w" "$label_w" "$label" "$val"; fi
        done
        [[ -n $msg ]] && printf '\n  %s\n' "$msg"
        msg=""
        tui_key 300 || return
        IFS='|' read -r key type label <<< "${TUI_SETTINGS[$sel]}"
        case $KEY in
            UP|k) (( sel > 0 )) && sel=$((sel - 1)) ;;
            DOWN|j) (( sel < n - 1 )) && sel=$((sel + 1)) ;;
            q|Q|ESC|LEFT) return ;;
            ' '|ENTER|RIGHT)
                eval "val=\${$key}"
                if [[ $type == bool ]]; then
                    hb_config_set "$key" $(( val == 1 ? 0 : 1 ))
                    continue
                fi
                [[ $KEY == ' ' ]] && continue
                tui_input "${label#  } (baru)" "$val"
                if tui_validate "$key" "$type" "$INPUT"; then
                    hb_config_set "$key" "$INPUT"; msg="${C_GREEN}✔ $key disimpan${C_RESET}"
                else
                    msg="${C_RED}✘ Nilai tidak valid untuk $key${C_RESET}"
                fi ;;
        esac
    done
}

tui_validate() {
    local key=$1 type=$2 v=$3
    case $type in
        int)
            hb_is_int "$v" || return 1
            case $key in
                WATER_DAILY_GOAL_ML) (( v <= 100000 )) ;;
                WATER_DEFAULT_ML) (( v >= 1 && v <= 5000 )) ;;
                FOCUS_DURATION_MIN|FOCUS_BREAK_MIN) (( v >= 1 && v <= 600 )) ;;
                *) (( v >= 1 && v <= 100000 )) ;;
            esac ;;
        time) [[ -z $v ]] || hb_is_time "$v" ;;
        dow) [[ $v =~ ^[1-7]$ ]] ;;
        formats) [[ $v =~ ^(xlsx|json|md)([ ,]+(xlsx|json|md))*$ ]] ;;
        *) return 0 ;;
    esac
}

tui_start_daemon() {
    tui_clear
    if (( D_DAEMON )); then tui_flash "Daemon sudah berjalan."; return; fi
    if hb_has systemctl && systemctl --user cat hydrabreak-daemon.service >/dev/null 2>&1; then
        systemctl --user start hydrabreak-daemon.service && tui_flash "▶ Daemon dijalankan via systemd." && return
    fi
    nohup "$HB_BIN" daemon >> "$HB_DATA_DIR/daemon.log" 2>&1 &
    sleep 1
    tui_flash "▶ Daemon berjalan di latar belakang (log: $HB_DATA_DIR/daemon.log)."
}

tui_vision_cell() {
    local age=$(( $(hb_now) - ${V_heartbeat:-0} ))
    if (( V_heartbeat == 0 || age > 15 )); then printf '%s' "${C_RED}tidak berjalan${C_RESET}"; return; fi
    case $V_status in
        aktif)
            if [[ $V_present == 1 ]]; then printf '%s' "${C_GREEN}●${C_RESET} ${V_distance:-?} cm · ${V_blink:-?} kedip/m"
            else printf '%s' "${C_DIM}○ tidak di depan layar${C_RESET}"; fi ;;
        *) printf '%s' "${C_YELLOW}${V_status:-?}${C_RESET}" ;;
    esac
}
tui_vision_posture_cell() {
    [[ $V_status == aktif && $V_present == 1 ]] || return 0
    case $V_posture in
        baik) printf '%s' "${C_GREEN}postur baik${C_RESET}" ;;
        kurang) printf '%s' "${C_YELLOW}postur: ${V_posture_detail:-kurang}${C_RESET}" ;;
        *) printf '%s' "${C_DIM}postur ?${C_RESET}" ;;
    esac
}

tui_apps() {
    tui_title "💻  Log aplikasi" "Aplikasi di depan layar saat kamu aktif · $(hb_app_method)"
    if [[ $APP_TRACKING != 1 ]]; then
        printf '\n  Pelacakan aplikasi dimatikan. Aktifkan di Pengaturan (APP_TRACKING).\n'; tui_pause; return
    fi
    printf '  [1] Hari ini\n  [2] 7 hari terakhir\n  [3] Bulan ini\n  [4] Linimasa hari ini\n  [5] Linimasa tanggal lain\n  [q] Kembali\n'
    tui_key 120 || return
    case $KEY in
        1) tui_pager "$(hb_apps_report daily)" ;;
        2) tui_pager "$(hb_apps_report weekly)" ;;
        3) tui_pager "$(hb_apps_report monthly)" ;;
        4) tui_pager "$(hb_apps_timeline)" ;;
        5) tui_input "Tanggal (YYYY-MM-DD)" "$(hb_date_add "$(hb_today)" '-1 day')"; tui_pager "$(hb_apps_timeline "$INPUT" 2>&1)" ;;
    esac
}

tui_timeline() {
    tui_title "🕒  Linimasa perangkat" "Nyala/mati, tidur, kunci layar, idle, USB, jaringan, baterai, aplikasi"
    printf '  [1] Hari ini\n  [2] Tanggal lain\n  [q] Kembali\n'
    tui_key 120 || return
    case $KEY in
        1) tui_pager "$(hb_device_timeline)" ;;
        2) tui_input "Tanggal (YYYY-MM-DD)" "$(hb_date_add "$(hb_today)" '-1 day')"; tui_pager "$(hb_device_timeline "$INPUT" 2>&1)" ;;
    esac
}

# Jalankan perintah interaktif di layar normal (keluar sementara dari TUI)
tui_run_outside() {
    tui_leave
    clear
    "$@"
    printf '\nTekan Enter untuk kembali ke HydraBreak…'; IFS= read -r _
    tui_enter
}

tui_vision() {
    while :; do
        hb_config_load
        tui_title "📷  Kamera — postur, mata, kehadiran" "Diproses lokal; gambar tidak pernah disimpan atau dikirim"
        hb_vision_status_text | sed '1d'
        echo
        if ! hb_vision_python >/dev/null; then
            printf '  [1] Pasang modul kamera (Python + MediaPipe, ±100 MB)\n  [q] Kembali\n'
            tui_key 300 || return
            case $KEY in 1) tui_run_outside "$HB_BIN" vision setup ;; *) return ;; esac
            continue
        fi
        printf '  [1] %s pemantauan\n' "$([[ $VISION_ENABLED == 1 ]] && echo Matikan || echo Aktifkan)"
        printf '  [2] Kalibrasi postur (duduk tegak 6 detik)\n  [3] Pratinjau kamera (jendela, untuk cek posisi)\n'
        printf '  [4] Jeda 30 menit   [5] Lanjutkan\n  [6] Pasang ulang modul\n  [q] Kembali\n'
        tui_key 300 || return
        case $KEY in
            1) if [[ $VISION_ENABLED == 1 ]]; then tui_run_outside "$HB_BIN" vision disable
               else tui_run_outside "$HB_BIN" vision enable; fi ;;
            2) tui_run_outside "$HB_BIN" vision calibrate --preview ;;
            3) tui_run_outside "$HB_BIN" vision preview ;;
            4) hb_vision_pause 30; tui_flash "📷 Kamera dijeda 30 menit." ;;
            5) hb_vision_pause off; tui_flash "📷 Kamera dilanjutkan." ;;
            6) tui_run_outside "$HB_BIN" vision setup ;;
            *) return ;;
        esac
    done
}

tui_help() {
    tui_pager "$(cat <<EOF
HydraBreak — Bantuan TUI

TOMBOL DASHBOARD
  w  Catat minum             e  Jeda mata 20-20-20 (terpandu)
  m  Jeda gerak (timer)      s  Peregangan terpandu (6 gerakan)
  p  Checklist postur        b  Jeda mindful: napas perlahan 1 menit
  k  Mulai/akhiri sesi kerja f  Mulai/hentikan sesi fokus
  n  Catat energi (1–5)      d  Jangan ganggu (DND)
  z  Tunda/lewati pengingat  D  Jalankan daemon pengingat
  r  Laporan                 x  Ekspor Excel/JSON/Markdown
  a  Log aplikasi            v  Kamera (postur/mata)
  l  Linimasa perangkat
  t  Telegram                c  Pengaturan
  i  Dasar ilmiah            q  Keluar

CARA KERJA
  • Daemon (hydrabreak daemon / systemd) yang mengirim notifikasi.
    TUI hanya menampilkan & mencatat. Menutup TUI tidak mematikan pengingat.
  • Pengingat dihitung dari aktivitas terakhir yang selesai, awal sesi
    kerja, atau notifikasi terakhir — mana yang paling baru.
  • Saat tidak ada input ≥ ${IDLE_BREAK_MIN} menit, HydraBreak mencatat "jeda alami"
    dan mereset timer mata/gerak/postur.
  • Semua data disimpan lokal di: $HB_DB

CLI
  hydrabreak help            daftar lengkap perintah
EOF
)"
}

tui_main() {
    [[ -t 0 && -t 1 ]] || hb_die "TUI membutuhkan terminal interaktif. Gunakan 'hydrabreak help' untuk perintah CLI."
    HB_SOURCE=tui
    tui_enter
    tui_refresh_data
    local now
    while :; do
        now=$(hb_now)
        (( now - TUI_DATA_AT >= 5 )) && tui_refresh_data
        # Fokus selesai saat TUI terbuka
        if (( D_FOCUS_START > 0 && D_FOCUS_START + D_FOCUS_MIN * 60 <= now )); then
            if hb_focus_finish complete; then
                local m; m=$(hb_reminder_message focus_done)
                hb_notify "${m%%"$HB_SEP"*}" "${m#*"$HB_SEP"}"
                printf '\a'; tui_flash "🎯 Sesi fokus selesai! Ambil jeda ${FOCUS_BREAK_MIN} menit." 15
            fi
            tui_refresh_data
        fi
        tui_draw_dashboard
        tui_key 1 || continue
        case $KEY in
            w|W) tui_water ;;
            a|A) tui_apps ;;
            l|L) tui_timeline ;;
            v|V) tui_vision ;;
            e|E) tui_eye_break ;;
            m|M|g) tui_move_break ;;
            s|S) tui_stretch ;;
            p|P) tui_posture ;;
            b|B) tui_breathing ;;
            k|K) tui_work_toggle ;;
            f|F) tui_focus ;;
            n|N) tui_mood ;;
            d) tui_dnd ;;
            D) tui_start_daemon ;;
            z|Z) tui_snooze ;;
            r|R) tui_report_menu ;;
            x|X) tui_export_menu ;;
            t|T) tui_telegram_menu ;;
            c|C) tui_settings ;;
            i|I) tui_pager "$(cat "$HB_ROOT/share/science.txt")" ;;
            '?'|h|H) tui_help ;;
            q|Q|ESC) break ;;
            *) tui_flash "Tombol tidak dikenal. Tekan [?] untuk bantuan." 2 ;;
        esac
        tui_clear
        tui_refresh_data
    done
}
