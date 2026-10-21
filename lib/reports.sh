# shellcheck shell=bash
# HydraBreak — ringkasan & laporan teks (harian, mingguan, bulanan, rentang).

# Kolom ringkasan per hari (urutan dipakai untuk parsing & ekspor)
HB_SUMMARY_COLS="day work_sec active_sec sessions water_ml water_count water_reminders eye_done eye_reminders move_done move_reminders stretch_done stretch_reminders posture_done posture_reminders break_done idle_breaks focus_done focus_interrupted focus_sec skipped snoozed energy_avg"

# SQL ringkasan per hari untuk rentang START..END (inklusif)
hb_summary_sql() {
    local s=$1 e=$2 c sel=""
    for c in $HB_SUMMARY_COLS; do
        case $c in
            day) sel+="days.day AS day" ;;
            work_sec|active_sec|sessions) sel+=", COALESCE(w.$c,0) AS $c" ;;
            energy_avg) sel+=", COALESCE(e.energy_avg,'') AS energy_avg" ;;
            *) sel+=", COALESCE(e.$c,0) AS $c" ;;
        esac
    done
    cat <<SQL
WITH RECURSIVE days(day) AS (
    SELECT date('$s') UNION ALL SELECT date(day,'+1 day') FROM days WHERE day < date('$e')
)
SELECT $sel
FROM days
LEFT JOIN v_work_daily  w ON w.day = days.day
LEFT JOIN v_event_daily e ON e.day = days.day
ORDER BY days.day;
SQL
}

# Menjumlahkan ringkasan rentang → variabel T_<kolom>, plus T_days_active
hb_summary_totals() {
    local s=$1 e=$2 c row i vals energy_sum=0 energy_n=0
    for c in $HB_SUMMARY_COLS; do eval "T_$c=0"; done
    T_days_active=0; T_days=0
    while IFS= read -r row; do
        [[ -n $row ]] || continue
        T_days=$((T_days + 1))
        IFS="$HB_SEP" read -r -a vals <<< "$row"
        i=0
        for c in $HB_SUMMARY_COLS; do
            case $c in
                day) ;;
                energy_avg)
                    if [[ -n ${vals[$i]:-} ]]; then
                        energy_sum=$(awk -v a="$energy_sum" -v b="${vals[$i]}" 'BEGIN{print a+b}')
                        energy_n=$((energy_n + 1))
                    fi ;;
                *) eval "T_$c=\$(( T_$c + ${vals[$i]:-0} ))" ;;
            esac
            i=$((i + 1))
        done
        (( ${vals[1]:-0} > 0 )) && T_days_active=$((T_days_active + 1))
    done < <(hb_sql "$(hb_summary_sql "$s" "$e")")
    if (( energy_n > 0 )); then
        T_energy_avg=$(awk -v a="$energy_sum" -v n="$energy_n" 'BEGIN{printf "%.1f", a/n}')
    else
        T_energy_avg=""
    fi
}

# "9/12 (75%)" atau "9 kali" bila tidak ada pengingat tercatat
hb_ratio() {
    local done=$1 rem=$2
    if (( rem > 0 && done <= rem )); then printf '%d/%d (%d%%)' "$done" "$rem" "$(hb_pct "$done" "$rem")"
    elif (( rem > 0 )); then printf '%d kali · %d pengingat' "$done" "$rem"
    else printf '%d kali' "$done"; fi
}

# Skor konsistensi = rata-rata penyelesaian pengingat (bukan skor kesehatan)
hb_consistency() {
    local done=$((T_eye_done + T_move_done + T_stretch_done + T_posture_done + T_water_count))
    local rem=$((T_eye_reminders + T_move_reminders + T_stretch_reminders + T_posture_reminders + T_water_reminders))
    if (( rem > 0 )); then echo "$(hb_pct "$done" "$rem")${1-%}"; else echo "–"; fi
}

hb_water_line() {
    local ml=$1 cnt=$2 goal=$3 days=${4:-1}
    if (( goal > 0 )); then
        local g=$((goal * days))
        printf '%d / %d ml (%d%%) · %d kali' "$ml" "$g" "$(hb_pct "$ml" "$g")" "$cnt"
    else
        printf '%d ml · %d kali' "$ml" "$cnt"
    fi
}

hb_report_daily() {
    local d=${1:-$(hb_today)} active
    hb_is_date "$d" || hb_die "Format tanggal harus YYYY-MM-DD"
    hb_summary_totals "$d" "$d"
    if (( T_active_sec > 0 )); then active=" (aktif ±$(hb_fmt_dur "$T_active_sec"))"; else active=""; fi
    local name=""; [[ -n $USER_NAME ]] && name=" — $USER_NAME"
    cat <<EOF
💧 HydraBreak — Laporan Harian$name
$(hb_fmt_date_long "$d")

⏱ Sesi kerja     : $(hb_fmt_dur "$T_work_sec")$active · $T_sessions sesi
💧 Air           : $(hb_water_line "$T_water_ml" "$T_water_count" "$WATER_DAILY_GOAL_ML")
👁 Jeda mata     : $(hb_ratio "$T_eye_done" "$T_eye_reminders")
🚶 Gerak         : $(hb_ratio "$T_move_done" "$T_move_reminders")
🤸 Peregangan    : $(hb_ratio "$T_stretch_done" "$T_stretch_reminders")
🪑 Cek postur    : $(hb_ratio "$T_posture_done" "$T_posture_reminders")
🧘 Jeda mindful  : $T_break_done kali · jeda alami (idle) $T_idle_breaks kali
🎯 Sesi fokus    : $T_focus_done selesai, $T_focus_interrupted dihentikan · $(hb_fmt_dur "$T_focus_sec")
⏭ Ditunda/lewat : $T_snoozed ditunda · $T_skipped dilewati
EOF
    [[ -n $T_energy_avg ]] && echo "⚡ Energi rata-rata: $T_energy_avg / 5"
    echo "📈 Konsistensi kebiasaan: $(hb_consistency)"
    hb_apps_report_section "$d" "$d" 5
    hb_vision_report_section "$d" "$d"
    echo
    echo "Catatan: angka di atas adalah indikator pencatatan & kebiasaan, bukan penilaian medis."
}

# Laporan multi-hari: weekly | monthly | range
hb_report_multi() {
    local title=$1 s=$2 e=$3 row vals best_day="" best_pct=-1 most_skip
    hb_summary_totals "$s" "$e"
    local days=$T_days avg_work=0 avg_water=0
    (( T_days_active > 0 )) && avg_work=$((T_work_sec / T_days_active))
    (( days > 0 )) && avg_water=$((T_water_ml / days))
    local name=""; [[ -n $USER_NAME ]] && name=" — $USER_NAME"
    cat <<EOF
📊 HydraBreak — $title$name
$(hb_fmt_date_short "$s") – $(hb_fmt_date_short "$e") ($days hari)

⏱ Total sesi kerja : $(hb_fmt_dur "$T_work_sec") · rata-rata $(hb_fmt_dur "$avg_work")/hari aktif · $T_days_active hari aktif
💧 Total air       : $(hb_water_line "$T_water_ml" "$T_water_count" "$WATER_DAILY_GOAL_ML" "$days") · rata-rata $avg_water ml/hari
👁 Jeda mata       : $(hb_ratio "$T_eye_done" "$T_eye_reminders")
🚶 Gerak           : $(hb_ratio "$T_move_done" "$T_move_reminders")
🤸 Peregangan      : $(hb_ratio "$T_stretch_done" "$T_stretch_reminders")
🪑 Cek postur      : $(hb_ratio "$T_posture_done" "$T_posture_reminders")
🧘 Jeda mindful    : $T_break_done kali · jeda alami $T_idle_breaks kali
🎯 Sesi fokus      : $T_focus_done selesai · $(hb_fmt_dur "$T_focus_sec")
⏭ Ditunda/dilewati : $T_snoozed / $T_skipped
EOF
    [[ -n $T_energy_avg ]] && echo "⚡ Energi rata-rata : $T_energy_avg / 5"
    echo "📈 Konsistensi     : $(hb_consistency)"
    echo
    echo "Per hari:"
    while IFS= read -r row; do
        [[ -n $row ]] || continue
        IFS="$HB_SEP" read -r -a vals <<< "$row"
        # indeks sesuai HB_SUMMARY_COLS
        local d=${vals[0]} work=${vals[1]} wml=${vals[4]}
        local done=$(( vals[5] + vals[7] + vals[9] + vals[11] + vals[13] ))
        local rem=$(( vals[6] + vals[8] + vals[10] + vals[12] + vals[14] ))
        local dow; dow=$(hb_sql "SELECT strftime('%w','$d');")
        printf '  %s %s · kerja %-7s · air %4s ml · mata %s · gerak %s · regang %s\n' \
            "${HB_DAYS_SHORT[$dow]}" "${d:8:2}/${d:5:2}" "$(hb_fmt_dur "$work")" "$wml" \
            "${vals[7]}" "${vals[9]}" "${vals[11]}"
        if (( rem > 0 )); then
            local p; p=$(hb_pct "$done" "$rem")
            (( p > best_pct )) && { best_pct=$p; best_day=$d; }
        fi
    done < <(hb_sql "$(hb_summary_sql "$s" "$e")")
    echo
    if [[ -n $best_day ]]; then
        echo "🏆 Hari paling konsisten : $(hb_fmt_date_long "$best_day") ($best_pct%)"
    fi
    most_skip=$(hb_sql "SELECT event_type, COUNT(*) FROM events
        WHERE status IN ('skipped','snoozed') AND date(created_at) BETWEEN '$s' AND '$e'
        GROUP BY event_type ORDER BY 2 DESC LIMIT 1;")
    if [[ -n $most_skip ]]; then
        echo "⚠ Paling sering dilewati : $(hb_type_label "${most_skip%%"$HB_SEP"*}") (${most_skip##*"$HB_SEP"}x)"
    fi
    hb_apps_report_section "$s" "$e" 8
    hb_vision_report_section "$s" "$e"
    echo
    echo "Catatan: skor konsistensi = persentase pengingat yang diselesaikan, bukan skor kesehatan klinis."
}

# Hitung rentang dari periode. Output: "START END JUDUL"
hb_period_range() {
    local period=$1 a=${2:-} b=${3:-} s e
    case $period in
        daily|harian|today|day)
            s=${a:-$(hb_today)}; e=$s; echo "$s $e Laporan_Harian" ;;
        yesterday|kemarin)
            s=$(hb_date_add "$(hb_today)" '-1 day'); echo "$s $s Laporan_Harian" ;;
        weekly|mingguan|week)
            e=${a:-$(hb_today)}; s=$(hb_date_add "$e" '-6 days'); echo "$s $e Laporan_Mingguan" ;;
        monthly|bulanan|month)
            if [[ $a =~ ^[0-9]{4}-[0-9]{2}$ ]]; then
                s="$a-01"; e=$(hb_date_add "$s" '+1 month'); e=$(hb_date_add "$e" '-1 day')
            else
                e=${a:-$(hb_today)}; s=$(hb_sql "SELECT date('$e','start of month');")
            fi
            echo "$s $e Laporan_Bulanan" ;;
        range|rentang)
            hb_is_date "$a" && hb_is_date "$b" || hb_die "Gunakan: range YYYY-MM-DD YYYY-MM-DD"
            [[ $a < $b || $a == "$b" ]] || hb_die "Tanggal awal harus ≤ tanggal akhir"
            echo "$a $b Laporan_Rentang" ;;
        *) hb_die "Periode tidak dikenal: $period (daily|weekly|monthly|range)" ;;
    esac
}

hb_report() {
    local period=${1:-daily} r s e title
    r=$(hb_period_range "$period" "${2:-}" "${3:-}") || return 1
    read -r s e title <<< "$r"
    hb_is_date "$s" && hb_is_date "$e" || hb_die "Tanggal tidak valid"
    title=${title//_/ }
    if [[ $s == "$e" ]]; then hb_report_daily "$s"
    else hb_report_multi "$title" "$s" "$e"; fi
}

# Status singkat untuk CLI / Telegram /stats
hb_status_text() {
    local now cur start active base r due line last_break since
    now=$(hb_now)
    hb_summary_totals "$(hb_today)" "$(hb_today)"
    cur=$(hb_work_current)
    if [[ -n $cur ]]; then
        IFS="$HB_SEP" read -r _ start active <<< "$cur"
        last_break=$(hb_last_break_epoch)
        (( last_break > start )) && since=$((now - last_break)) || since=$((now - start))
        echo "⏱ Sesi kerja aktif: $(hb_fmt_clock $((now - start))) (sejak $(hb_sql "SELECT time(started_at) FROM work_sessions WHERE ended_at IS NULL ORDER BY id DESC LIMIT 1;"))"
        echo "⏳ Sejak jeda terakhir: $(hb_fmt_dur "$since")"
    else
        echo "⏱ Tidak ada sesi kerja aktif."
    fi
    echo "📅 Hari ini: kerja $(hb_fmt_dur "$T_work_sec") · air $T_water_ml ml · mata $T_eye_done · gerak $T_move_done · regang $T_stretch_done · postur $T_posture_done · fokus $T_focus_done"
    local f; f=$(hb_focus_current)
    if [[ -n $f ]]; then
        local fs=${f%%"$HB_SEP"*} fm=${f##*"$HB_SEP"}
        echo "🎯 Fokus berjalan: sisa $(hb_fmt_countdown $((fs + fm * 60 - now)))"
    fi
    if [[ $APP_TRACKING == 1 ]]; then
        local top; top=$(hb_apps_top_line "$(hb_today)" 3)
        [[ -n $top ]] && echo "💻 Aplikasi hari ini: $top"
    fi
    if [[ $VISION_ENABLED == 1 ]] && hb_vision_active; then
        echo "📷 Kamera: $([[ $V_present == 1 ]] && echo "hadir · ${V_distance:-?} cm · postur ${V_posture:-?}" || echo "tidak di depan layar")"
    fi
    hb_dnd_active && echo "🔕 Jangan ganggu sampai $(hb_sql "SELECT time($(hb_dnd_until),'unixepoch','localtime');")"
    base=$(hb_reminder_base)
    if [[ -n $base ]]; then
        hb_rs_load
        line="🔔 Berikutnya:"
        for r in $HB_REMINDER_TYPES; do
            hb_reminder_enabled "$r" || continue
            due=$(hb_reminder_due_in "$r" "$now" "$base")
            if (( due <= 0 )); then line+=" $r SEKARANG ·"; else line+=" $r $(hb_fmt_dur "$due") ·"; fi
        done
        echo "${line% ·}"
    fi
}
