# shellcheck shell=bash
# HydraBreak — ekspor data ke Excel (.xlsx, lihat xlsx.sh), JSON, dan Markdown.

hb_events_sql() {
    echo "SELECT id, created_at, event_type, status, amount_ml, duration_sec, value, source, note
          FROM events WHERE date(created_at) BETWEEN '$1' AND '$2' ORDER BY created_at, id;"
}
hb_sessions_sql() {
    echo "SELECT id, started_at, ended_at,
                 MAX(0, strftime('%s', COALESCE(ended_at, datetime('now','localtime'))) - strftime('%s', started_at)) AS duration_sec,
                 active_sec, source, note
          FROM work_sessions WHERE date(started_at) BETWEEN '$1' AND '$2' ORDER BY started_at;"
}

# Normalisasi daftar format: "all" → xlsx json md ("csv"/"excel" dialihkan ke xlsx)
hb_export_formats() {
    local f=${1:-$EXPORT_FORMATS} out="" x
    [[ $f == all ]] && f="xlsx json md"
    f=${f//,/ }
    for x in $f; do
        case $x in
            xlsx|excel|xls|csv) x=xlsx ;;
            json) ;;
            md|markdown) x=md ;;
            *) hb_die "Format tidak dikenal: $x (xlsx|json|md|all)" ;;
        esac
        case " $out " in *" $x "*) ;; *) out+="$x " ;; esac
    done
    echo "${out% }"
}

# hb_export PERIOD [FORMATS] [ARG1] [ARG2]
# Mencetak path file yang dibuat (satu per baris) ke stdout.
hb_export() {
    local period=${1:-daily} formats r s e title prefix f
    formats=$(hb_export_formats "${2:-}")
    r=$(hb_period_range "$period" "${3:-}" "${4:-}") || return 1
    read -r s e title <<< "$r"
    hb_is_date "$s" && hb_is_date "$e" || hb_die "Tanggal tidak valid"
    mkdir -p "$HB_EXPORT_DIR"
    local kind
    case $title in *Harian) kind=daily ;; *Mingguan) kind=weekly ;; *Bulanan) kind=monthly ;; *) kind=range ;; esac
    if [[ $s == "$e" ]]; then prefix="$HB_EXPORT_DIR/hydrabreak_${kind}_${s}"
    else prefix="$HB_EXPORT_DIR/hydrabreak_${kind}_${s}_${e}"; fi

    for f in $formats; do
        case $f in
            xlsx)
                hb_export_xlsx "$s" "$e" "$kind" "$title" "${prefix}.xlsx" || hb_die "Ekspor Excel gagal (butuh zip: sudo apt install zip)"
                echo "${prefix}.xlsx" ;;
            json)
                hb_export_json "$s" "$e" "$kind" > "${prefix}.json" || hb_die "Ekspor JSON gagal (butuh jq dan sqlite3 ≥ 3.33)"
                echo "${prefix}.json" ;;
            md)
                hb_export_md "$s" "$e" "$title" > "${prefix}.md"
                echo "${prefix}.md" ;;
        esac
    done
}

hb_export_json() {
    local s=$1 e=$2 kind=$3 tmp
    hb_has jq || return 1
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/hydrabreak.XXXXXX") || return 1
    { hb_sql_mode json "$(hb_summary_sql "$s" "$e")"; } > "$tmp/summary" || { rm -rf "$tmp"; return 1; }
    hb_sql_mode json "$(hb_events_sql "$s" "$e")" > "$tmp/events"
    hb_sql_mode json "$(hb_sessions_sql "$s" "$e")" > "$tmp/sessions"
    hb_sql_mode json "$(hb_apps_summary_sql "$s" "$e");" > "$tmp/apps"
    hb_sql_mode json "SELECT app, title, started_at, ended_at, duration_sec FROM app_usage
                      WHERE date(started_at) BETWEEN '$s' AND '$e' ORDER BY started_at;" > "$tmp/app_usage"
    hb_sql_mode json "SELECT app, event, created_at FROM app_events
                      WHERE date(created_at) BETWEEN '$s' AND '$e' ORDER BY created_at, id;" > "$tmp/app_events"
    hb_sql_mode json "SELECT * FROM v_vision_daily WHERE day BETWEEN '$s' AND '$e' ORDER BY day;" > "$tmp/vision"
    local x; for x in summary events sessions apps app_usage app_events vision; do [[ -s $tmp/$x ]] || echo '[]' > "$tmp/$x"; done
    hb_summary_totals "$s" "$e"
    jq -n \
        --arg app "HydraBreak" --arg version "$HB_VERSION" --arg period "$kind" \
        --arg start "$s" --arg end "$e" --arg generated "$(date '+%Y-%m-%dT%H:%M:%S%z')" \
        --argjson work "$T_work_sec" --argjson active "$T_active_sec" --argjson water "$T_water_ml" \
        --argjson goal "${WATER_DAILY_GOAL_ML:-0}" --arg consistency "$(hb_consistency "")" \
        --slurpfile summary "$tmp/summary" --slurpfile events "$tmp/events" --slurpfile sessions "$tmp/sessions" \
        --slurpfile apps "$tmp/apps" --slurpfile usage "$tmp/app_usage" --slurpfile appev "$tmp/app_events" \
        --slurpfile vision "$tmp/vision" \
        '{
            app: $app, version: $version, period: $period,
            range: { start: $start, end: $end }, generated_at: $generated,
            totals: {
                work_sec: $work, active_sec: $active, water_ml: $water,
                water_daily_goal_ml: $goal,
                consistency_pct: (if $consistency == "–" then null else ($consistency | tonumber) end)
            },
            daily_summary: $summary[0], work_sessions: $sessions[0], events: $events[0],
            apps: { summary: $apps[0], usage: $usage[0], open_close: $appev[0] },
            vision_daily: $vision[0],
            disclaimer: "Indikator pencatatan & kebiasaan, bukan penilaian medis."
        }'
    local rc=$?
    rm -rf "$tmp"
    return $rc
}

hb_md_escape() { local s=${1//|/\\|}; printf '%s' "${s//$'\n'/ }"; }

hb_export_md() {
    local s=$1 e=$2 title=${3//_/ } row vals
    echo "# HydraBreak — $title"
    echo
    if [[ $s == "$e" ]]; then echo "**Tanggal:** $(hb_fmt_date_long "$s")  "
    else echo "**Periode:** $(hb_fmt_date_long "$s") – $(hb_fmt_date_long "$e")  "; fi
    echo "**Dibuat:** $(date '+%F %T')"
    echo
    hb_summary_totals "$s" "$e"
    echo "## Ringkasan"
    echo
    echo "| Metrik | Nilai |"
    echo "|---|---|"
    echo "| Sesi kerja tercatat | $(hb_fmt_dur "$T_work_sec") ($T_sessions sesi) |"
    (( T_active_sec > 0 )) && echo "| Estimasi waktu aktif | $(hb_fmt_dur "$T_active_sec") |"
    echo "| Air dicatat | $(hb_water_line "$T_water_ml" "$T_water_count" "$WATER_DAILY_GOAL_ML" "$T_days") |"
    echo "| Jeda mata (20-20-20) | $(hb_ratio "$T_eye_done" "$T_eye_reminders") |"
    echo "| Gerak / berdiri | $(hb_ratio "$T_move_done" "$T_move_reminders") |"
    echo "| Peregangan | $(hb_ratio "$T_stretch_done" "$T_stretch_reminders") |"
    echo "| Cek postur | $(hb_ratio "$T_posture_done" "$T_posture_reminders") |"
    echo "| Jeda mindful | $T_break_done kali |"
    echo "| Jeda alami (idle) | $T_idle_breaks kali |"
    echo "| Sesi fokus | $T_focus_done selesai, $T_focus_interrupted dihentikan ($(hb_fmt_dur "$T_focus_sec")) |"
    echo "| Ditunda / dilewati | $T_snoozed / $T_skipped |"
    [[ -n $T_energy_avg ]] && echo "| Energi rata-rata | $T_energy_avg / 5 |"
    echo "| Konsistensi kebiasaan | $(hb_consistency) |"
    echo
    if [[ $s != "$e" ]]; then
        echo "## Per hari"
        echo
        echo "| Tanggal | Kerja | Air (ml) | Mata | Gerak | Regang | Postur | Fokus | Lewat |"
        echo "|---|---|---:|---|---|---|---|---:|---:|"
        while IFS= read -r row; do
            [[ -n $row ]] || continue
            IFS="$HB_SEP" read -r -a vals <<< "$row"
            printf '| %s | %s | %s | %s/%s | %s/%s | %s/%s | %s/%s | %s | %s |\n' \
                "${vals[0]}" "$(hb_fmt_dur "${vals[1]}")" "${vals[4]}" \
                "${vals[7]}" "${vals[8]}" "${vals[9]}" "${vals[10]}" \
                "${vals[11]}" "${vals[12]}" "${vals[13]}" "${vals[14]}" \
                "${vals[17]}" "$(( vals[20] + vals[21] ))"
        done < <(hb_sql "$(hb_summary_sql "$s" "$e")")
        echo
    fi
    local app sec cnt op cl f l total
    total=$(hb_apps_total_sec "$s" "$e")
    if (( total > 0 )); then
        echo "## Aplikasi"
        echo
        echo "| Aplikasi | Waktu di depan | Porsi | Kali fokus | Dibuka | Ditutup |"
        echo "|---|---|---:|---:|---:|---:|"
        while IFS="$HB_SEP" read -r app sec cnt op cl f l; do
            [[ -n $app ]] || continue
            printf '| %s | %s | %d%% | %d | %d | %d |\n' "$(hb_md_escape "$app")" "$(hb_fmt_dur "$sec")" "$(hb_pct "$sec" "$total")" "$cnt" "$op" "$cl"
        done < <(hb_sql "$(hb_apps_summary_sql "$s" "$e" 25);")
        echo
    fi
    local vis; vis=$(hb_vision_report_section "$s" "$e")
    if [[ -n $vis ]]; then
        echo "## Kamera"
        printf '%s\n' "$vis" | sed '1,2d; s/^  /- /'
        echo
    fi
    echo "## Log aktivitas"
    echo
    echo "| Waktu | Aktivitas | Status | Detail | Sumber | Catatan |"
    echo "|---|---|---|---|---|---|"
    local id ts type st ml dur val src note detail n=0
    while IFS="$HB_SEP" read -r id ts type st ml dur val src note; do
        [[ -n $id ]] || continue
        [[ $st == notified ]] && continue
        detail=""
        [[ -n $ml ]] && detail="$ml ml"
        [[ -n $dur ]] && detail="$(hb_fmt_dur "$dur")"
        [[ -n $val ]] && detail="$val/5"
        printf '| %s | %s | %s | %s | %s | %s |\n' "$ts" "$(hb_type_label "$type")" "$st" "$detail" "$src" "$(hb_md_escape "$note")"
        n=$((n + 1))
    done < <(hb_sql "$(hb_events_sql "$s" "$e")")
    (( n == 0 )) && echo "| – | Belum ada aktivitas tercatat | | | | |"
    echo
    echo "> Angka di laporan ini adalah indikator pencatatan & kebiasaan, bukan diagnosis atau penilaian medis."
}
