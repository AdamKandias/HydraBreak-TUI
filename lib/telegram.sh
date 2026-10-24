# shellcheck shell=bash
# HydraBreak — integrasi Telegram Bot API (laporan, pengingat, perintah bot).

HB_TG_POLL_TIMEOUT=30

hb_tg_configured() { [[ -n $TELEGRAM_BOT_TOKEN && -n $TELEGRAM_CHAT_ID ]]; }
hb_tg_ready()      { [[ $TELEGRAM_ENABLED == 1 ]] && hb_tg_configured; }
hb_tg_primary()    { echo "${TELEGRAM_CHAT_ID%%,*}"; }

# hb_tg_api METHOD [argumen curl...]
# Token dikirim lewat stdin (curl -K -) agar tidak terlihat di daftar proses.
hb_tg_api() {
    local method=$1; shift
    [[ -n $TELEGRAM_BOT_TOKEN ]] || { echo '{"ok":false,"description":"TELEGRAM_BOT_TOKEN kosong"}'; return 1; }
    hb_has curl || hb_die "curl belum terpasang"
    printf 'url = "https://api.telegram.org/bot%s/%s"\n' "$TELEGRAM_BOT_TOKEN" "$method" |
        curl -sS --max-time $((HB_TG_POLL_TIMEOUT + 15)) -K - "$@"
}

hb_tg_ok() { [[ $(printf '%s' "$1" | jq -r '.ok // false' 2>/dev/null) == true ]]; }

# hb_tg_send TEXT [CHAT_ID] [REPLY_MARKUP_JSON]
hb_tg_send() {
    local text=$1 chat=${2:-$(hb_tg_primary)} markup=${3:-} resp
    (( ${#text} > 4000 )) && text="${text:0:3990}…"
    if [[ -n $markup ]]; then
        resp=$(hb_tg_api sendMessage -d "chat_id=$chat" --data-urlencode "text=$text" --data-urlencode "reply_markup=$markup")
    else
        resp=$(hb_tg_api sendMessage -d "chat_id=$chat" --data-urlencode "text=$text")
    fi
    hb_tg_ok "$resp" || { hb_warn "Telegram sendMessage gagal: $(printf '%s' "$resp" | jq -r '.description // .' 2>/dev/null)"; return 1; }
}

# hb_tg_send_doc FILE [CAPTION] [CHAT_ID]
hb_tg_send_doc() {
    local file=$1 caption=${2:-} chat=${3:-$(hb_tg_primary)} resp
    [[ -f $file ]] || return 1
    # curl.exe di Git Bash butuh path Windows untuk lampiran
    [[ $HB_OS == windows ]] && file=$(hb_native_path "$file")
    resp=$(hb_tg_api sendDocument -F "chat_id=$chat" -F "document=@$file" -F "caption=$caption")
    hb_tg_ok "$resp" || { hb_warn "Telegram sendDocument gagal: $(printf '%s' "$resp" | jq -r '.description // .' 2>/dev/null)"; return 1; }
}

# Kirim laporan (+ lampiran ekspor) ke chat utama. PERIOD: daily|weekly|monthly
hb_tg_send_report() {
    local period=${1:-daily} arg=${2:-} chat=${3:-$(hb_tg_primary)} f
    hb_tg_configured || { hb_warn "Telegram belum dikonfigurasi (token & chat id)"; return 1; }
    hb_tg_send "$(hb_report "$period" "$arg")" "$chat" || return 1
    if [[ $REPORT_ATTACH_EXPORT == 1 ]]; then
        while IFS= read -r f; do
            [[ -n $f ]] && hb_tg_send_doc "$f" "" "$chat"
        done < <(hb_export "$period" "" "$arg")
    fi
}

hb_tg_send_reminder() {
    local type=$1 title=$2 body=$3 markup
    markup=$(jq -cn --arg t "$type" --arg sn "⏰ Tunda ${SNOOZE_MIN}m" '{inline_keyboard: [[
        {text: "✔ Selesai", callback_data: ("done:" + $t)},
        {text: $sn,         callback_data: ("snooze:" + $t)},
        {text: "Lewati",    callback_data: ("skip:" + $t)}
    ]]}')
    [[ $type == longwork || $type == vision* ]] && markup=""
    hb_tg_send "$title
$body" "$(hb_tg_primary)" "$markup"
}

# Menampilkan chat id dari pesan terbaru yang diterima bot
# hb_tg_chatid [DETIK_MENUNGGU] — tampilkan chat id dari pesan yang diterima bot.
# Dengan DETIK_MENUNGGU > 0, tunggu (long polling) sampai ada pesan masuk.
hb_tg_chatid() {
    local wait=${1:-0} resp list end
    end=$(( $(hb_now) + wait ))
    while :; do
        resp=$(HB_TG_POLL_TIMEOUT=10 hb_tg_api getUpdates -d "timeout=$(( wait > 0 ? 10 : 0 ))") || hb_die "Gagal menghubungi Telegram (cek koneksi internet)"
        hb_tg_ok "$resp" || hb_die "Telegram: $(printf '%s' "$resp" | jq -r '.description')"
        list=$(printf '%s' "$resp" | jq -r '[.result[] | (.message // .callback_query.message // .my_chat_member // empty) | .chat
                | "\(.id)\t\(.first_name // .title // "")\t@\(.username // "-")"] | unique | .[]')
        [[ -n $list ]] && break
        if (( $(hb_now) >= end )); then
            hb_warn "Belum ada pesan masuk ke bot. Buka bot kamu di Telegram, kirim /start, lalu jalankan perintah ini lagi."
            hb_warn "(Jika layanan bot sedang berjalan, pesan bisa sudah terambil olehnya — hentikan dulu: hydrabreak uninstall-service)"
            return 1
        fi
        (( wait > 0 )) && printf '.' >&2
    done
    (( wait > 0 )) && echo >&2
    echo "Chat yang ditemukan (chat_id  nama  username):"
    printf '%s\n' "$list"
}

hb_tg_set_commands() {
    hb_tg_api setMyCommands --data-urlencode 'commands=[
        {"command":"today","description":"Laporan hari ini"},
        {"command":"week","description":"Laporan 7 hari terakhir"},
        {"command":"month","description":"Laporan bulan ini"},
        {"command":"stats","description":"Status & statistik singkat"},
        {"command":"apps","description":"Log aplikasi: /apps | /apps week"},
        {"command":"cam","description":"Status kamera (postur, jarak, kedipan)"},
        {"command":"water","description":"Catat minum, mis. /water 250"},
        {"command":"done","description":"Catat jeda: eye move stretch posture break"},
        {"command":"work","description":"Sesi kerja: /work start | stop"},
        {"command":"focus","description":"Fokus: /focus 50 | stop"},
        {"command":"mood","description":"Catat energi 1-5"},
        {"command":"dnd","description":"Jangan ganggu: /dnd 60 | off"},
        {"command":"export","description":"Ekspor: /export day|week|month"},
        {"command":"help","description":"Bantuan"}]' >/dev/null 2>&1 || true
}

hb_tg_help_text() {
    cat <<'EOF'
💧 HydraBreak Bot — perintah:

/today            laporan hari ini
/week             laporan 7 hari terakhir
/month            laporan bulan ini
/stats            status sesi & pengingat berikutnya
/apps [week]      log aplikasi (durasi, buka/tutup)
/cam              status kamera
/water [ml]       catat minum (default dari config)
/done <jenis>     eye | move | stretch | posture | break
/skip <jenis>     lewati pengingat
/work start|stop  mulai/akhiri sesi kerja
/focus [menit]    mulai sesi fokus · /focus stop
/mood <1-5> [catatan]  catat tingkat energi
/dnd <menit>|off  jangan ganggu
/export [day|week|month]  kirim file Excel, JSON, Markdown
EOF
}

hb_tg_authorized() {
    local id
    for id in ${TELEGRAM_CHAT_ID//,/ }; do
        [[ $1 == "$id" || $2 == "$id" ]] && return 0
    done
    return 1
}

# Jalankan perintah bot; output = teks balasan
hb_tg_handle_command() {
    local text=$1 chat=$2 cmd args a1 a2 t
    cmd=${text%% *}; [[ $text == *" "* ]] && args=${text#* } || args=""
    cmd=${cmd%%@*}; cmd=$(printf '%s' "$cmd" | tr 'A-Z' 'a-z')
    read -r a1 a2 <<< "$args"
    case $cmd in
        /start|/help|/bantuan) hb_tg_help_text ;;
        /today|/hari) hb_report daily ;;
        /yesterday|/kemarin) hb_report yesterday ;;
        /week|/minggu) hb_report weekly ;;
        /month|/bulan) hb_report monthly ;;
        /stats|/status) hb_status_text ;;
        /apps|/aplikasi)
            case $a1 in week|minggu) hb_apps_report weekly ;; month|bulan) hb_apps_report monthly ;; *) hb_apps_report daily ;; esac ;;
        /cam|/kamera) hb_vision_status_text ;;
        /water|/minum|/air)
            local ml=${a1:-$WATER_DEFAULT_ML}
            if hb_is_int "$ml" && (( ml > 0 && ml <= 5000 )); then
                local rest=${args#"$a1"}; hb_mark_done water "${rest# }" "$ml"
                hb_summary_totals "$(hb_today)" "$(hb_today)"
                echo "💧 Tercatat $ml ml. Hari ini: $(hb_water_line "$T_water_ml" "$T_water_count" "$WATER_DAILY_GOAL_ML")"
            else echo "Format: /water 250"; fi ;;
        /done|/selesai|/skip|/lewat)
            t=$(hb_norm_type "${a1:-}")
            if [[ -z $t || $t == water || $t == focus ]]; then
                echo "Format: $cmd eye|move|stretch|posture|break"
            elif [[ $cmd == /skip || $cmd == /lewat ]]; then
                hb_mark_skip "$t"; echo "⏭ $(hb_type_label "$t") dilewati."
            else
                hb_mark_done "$t" "$a2"; echo "✔ $(hb_type_label "$t") tercatat. Mantap!"
            fi ;;
        /work|/kerja)
            case $a1 in
                start|mulai) if hb_work_start; then echo "⏱ Sesi kerja dimulai."; else echo "Sesi kerja sudah berjalan."; fi ;;
                stop|selesai) if hb_work_stop; then echo "⏹ Sesi kerja diakhiri."; else echo "Tidak ada sesi kerja aktif."; fi ;;
                *) hb_status_text ;;
            esac ;;
        /focus|/fokus)
            if [[ $a1 == stop ]]; then
                if hb_focus_finish stop; then echo "⏹ Sesi fokus dihentikan."; else echo "Tidak ada sesi fokus."; fi
            else
                local m=${a1:-$FOCUS_DURATION_MIN}
                if ! hb_is_int "$m" || (( m < 1 || m > 600 )); then echo "Format: /focus 50"
                elif ( hb_focus_start "$m" ) 2>/dev/null; then echo "🎯 Fokus $m menit dimulai. Semangat!"
                else echo "Sesi fokus sudah berjalan. /focus stop untuk menghentikan."; fi
            fi ;;
        /mood|/energi)
            if [[ $a1 =~ ^[1-5]$ ]]; then local rest=${args#"$a1"}; hb_log_mood "$a1" "${rest# }"; echo "⚡ Energi $a1/5 tercatat."
            else echo "Format: /mood 1-5 [catatan]"; fi ;;
        /dnd)
            if [[ $a1 == off || $a1 == 0 ]]; then hb_dnd_set off; echo "🔔 Mode jangan ganggu dimatikan."
            elif hb_is_int "${a1:-}"; then hb_dnd_set "$a1"; echo "🔕 Jangan ganggu selama $a1 menit."
            else echo "Format: /dnd 60 atau /dnd off"; fi ;;
        /export|/ekspor)
            local p=daily
            case $a1 in week|weekly|minggu) p=weekly ;; month|monthly|bulan) p=monthly ;; esac
            echo "__EXPORT__ $p" ;;
        *) echo "Perintah tidak dikenal. Ketik /help" ;;
    esac
}

hb_tg_handle_callback() {
    local data=$1 action type
    action=${data%%:*}; type=$(hb_norm_type "${data#*:}")
    [[ -n $type ]] || { echo "Tidak dikenal"; return; }
    case $action in
        done)   hb_mark_done "$type"; echo "✔ $(hb_type_label "$type") selesai" ;;
        snooze) hb_mark_snooze "$type"; echo "⏰ Ditunda $SNOOZE_MIN menit" ;;
        skip)   hb_mark_skip "$type"; echo "⏭ Dilewati" ;;
        *) echo "Tidak dikenal" ;;
    esac
}

# Loop long-polling bot
hb_bot_loop() {
    hb_has jq || hb_die "jq belum terpasang. Jalankan: sudo apt install jq"
    if ! hb_tg_configured; then
        hb_log "Telegram belum dikonfigurasi (TELEGRAM_BOT_TOKEN / TELEGRAM_CHAT_ID). Bot tidak dijalankan."
        return 0
    fi
    HB_SOURCE=telegram
    mkdir -p "$HB_RUN_DIR"; echo $$ > "$HB_RUN_DIR/telegram.pid"
    hb_log "HydraBreak bot berjalan (chat diizinkan: $TELEGRAM_CHAT_ID)"
    hb_tg_set_commands
    local offset resp line kind uid chat from text cbid msgid reply fail=0
    while :; do
        hb_config_load
        offset=$(hb_state_get tg_offset 0)
        resp=$(hb_tg_api getUpdates -d "offset=$offset" -d "timeout=$HB_TG_POLL_TIMEOUT" \
                 --data-urlencode 'allowed_updates=["message","callback_query"]' 2>/dev/null)
        if ! hb_tg_ok "$resp"; then
            fail=$((fail + 1))
            hb_log "getUpdates gagal ($fail): $(printf '%s' "$resp" | jq -r '.description // "koneksi"' 2>/dev/null)"
            sleep $(( fail < 6 ? fail * 5 : 30 ))
            continue
        fi
        fail=0
        while IFS="$HB_SEP" read -r kind uid chat from text cbid msgid; do
            [[ -n $uid ]] || continue
            hb_state_set tg_offset $((uid + 1))
            if ! hb_tg_authorized "$chat" "$from"; then
                hb_log "Ditolak: chat=$chat from=$from"
                [[ $kind == msg ]] && hb_tg_send "⛔ Akses ditolak. Chat ID kamu: $chat" "$chat" >/dev/null 2>&1
                continue
            fi
            if [[ $kind == cb ]]; then
                reply=$(hb_tg_handle_callback "$text")
                hb_tg_api answerCallbackQuery -d "callback_query_id=$cbid" --data-urlencode "text=$reply" >/dev/null 2>&1
                hb_tg_api editMessageReplyMarkup -d "chat_id=$chat" -d "message_id=$msgid" \
                    --data-urlencode 'reply_markup={"inline_keyboard":[]}' >/dev/null 2>&1
                hb_tg_send "$reply" "$chat" >/dev/null 2>&1
                continue
            fi
            [[ $text == /* ]] || { hb_tg_send "Ketik /help untuk daftar perintah." "$chat"; continue; }
            hb_log "Perintah: $text"
            reply=$(hb_tg_handle_command "$text" "$chat" 2>&1)
            if [[ $reply == "__EXPORT__ "* ]]; then
                local p=${reply#__EXPORT__ } f
                hb_tg_send "📦 Menyiapkan ekspor $p (Excel, JSON, Markdown)…" "$chat"
                while IFS= read -r f; do [[ -n $f ]] && hb_tg_send_doc "$f" "" "$chat"; done \
                    < <(hb_export "$p" "")
            else
                hb_tg_send "$reply" "$chat"
            fi
        done < <(printf '%s' "$resp" | jq -r '.result[] |
            (if .callback_query then
                ["cb", .update_id, .callback_query.message.chat.id, .callback_query.from.id,
                 .callback_query.data, .callback_query.id, .callback_query.message.message_id]
             else
                ["msg", .update_id, (.message.chat.id // ""), (.message.from.id // ""),
                 ((.message.text // "") | gsub("[\n\r\t]"; " ")), "", ""]
             end) | map(tostring) | join("\u001f")')
    done
}
