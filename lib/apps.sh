# shellcheck shell=bash
# HydraBreak — log aplikasi: aplikasi apa yang dipakai, berapa lama, berapa kali dibuka/ditutup.
#
# Daemon mengambil sampel tiap APP_SAMPLE_SEC detik (lihat hb_sensor_stream di platform.sh):
#   • app_usage  : rentang waktu sebuah aplikasi berada di depan (foreground) — selama
#                  pengguna aktif. Saat idle/layar terkunci, rentang ditutup.
#   • app_events : aplikasi "dibuka" (muncul di daftar jendela) & "ditutup" (hilang
#                  dari daftar dua sampel berturut-turut, agar tidak salah karena kedipan).
# Yang dicatat hanya nama aplikasi (dan judul jendela bila APP_TRACK_TITLES=1).

# Normalisasi nama proses/kelas jendela → nama aplikasi yang ramah. stdin → stdout (satu per baris)
hb_app_norm() {
    awk -v ex="${APP_TRACK_EXCLUDE:-}" '
    BEGIN {
        n = split(tolower(ex), e, /[ ]*,[ ]*/); for (i = 1; i <= n; i++) if (e[i] != "") excl[e[i]] = 1
        m["code"]="Visual Studio Code"; m["code-oss"]="Visual Studio Code"; m["code - oss"]="Visual Studio Code"
        m["code-insiders"]="Visual Studio Code"; m["code - insiders"]="Visual Studio Code"; m["visual studio code"]="Visual Studio Code"
        m["vscodium"]="VSCodium"; m["codium"]="VSCodium"; m["cursor"]="Cursor"; m["zed"]="Zed"
        m["google-chrome"]="Google Chrome"; m["chrome"]="Google Chrome"; m["google chrome"]="Google Chrome"; m["chromium"]="Chromium"; m["chromium-browser"]="Chromium"
        m["brave-browser"]="Brave Browser"; m["brave"]="Brave Browser"; m["brave browser"]="Brave Browser"
        m["firefox"]="Firefox"; m["firefox-esr"]="Firefox"; m["org.mozilla.firefox"]="Firefox"; m["navigator"]="Firefox"
        m["msedge"]="Microsoft Edge"; m["microsoft-edge"]="Microsoft Edge"; m["microsoft edge"]="Microsoft Edge"; m["safari"]="Safari"; m["arc"]="Arc"; m["opera"]="Opera"
        m["gnome-terminal-server"]="Terminal"; m["gnome-terminal"]="Terminal"; m["org.gnome.terminal"]="Terminal"
        m["org.gnome.ptyxis"]="Terminal"; m["ptyxis"]="Terminal"; m["kgx"]="Terminal"; m["org.gnome.console"]="Terminal"
        m["konsole"]="Konsole"; m["windowsterminal"]="Windows Terminal"; m["mintty"]="Git Bash"; m["iterm2"]="iTerm2"
        m["terminal"]="Terminal"; m["alacritty"]="Alacritty"; m["kitty"]="kitty"; m["wezterm-gui"]="WezTerm"; m["cmd"]="Command Prompt"; m["powershell"]="PowerShell"; m["pwsh"]="PowerShell"
        m["org.gnome.nautilus"]="Files"; m["nautilus"]="Files"; m["dolphin"]="Dolphin"; m["explorer"]="File Explorer"; m["finder"]="Finder"
        m["slack"]="Slack"; m["discord"]="Discord"; m["spotify"]="Spotify"; m["zoom"]="Zoom"; m["zoom.us"]="Zoom"
        m["ms-teams"]="Microsoft Teams"; m["teams"]="Microsoft Teams"; m["microsoft teams"]="Microsoft Teams"; m["microsoft teams (work or school)"]="Microsoft Teams"
        m["whatsapp"]="WhatsApp"; m["whatsapp.root"]="WhatsApp"; m["telegram-desktop"]="Telegram"; m["telegramdesktop"]="Telegram"; m["org.telegram.desktop"]="Telegram"; m["telegram"]="Telegram"
        m["obsidian"]="Obsidian"; m["notion"]="Notion"; m["postman"]="Postman"; m["figma"]="Figma"; m["figma_agent"]=""
        m["winword"]="Microsoft Word"; m["microsoft word"]="Microsoft Word"; m["excel"]="Microsoft Excel"; m["microsoft excel"]="Microsoft Excel"
        m["powerpnt"]="Microsoft PowerPoint"; m["microsoft powerpoint"]="Microsoft PowerPoint"; m["outlook"]="Microsoft Outlook"; m["olk"]="Microsoft Outlook"
        m["libreoffice-writer"]="LibreOffice Writer"; m["libreoffice-calc"]="LibreOffice Calc"; m["libreoffice-impress"]="LibreOffice Impress"; m["soffice"]="LibreOffice"; m["soffice.bin"]="LibreOffice"
        m["jetbrains-idea"]="IntelliJ IDEA"; m["idea64"]="IntelliJ IDEA"; m["jetbrains-pycharm"]="PyCharm"; m["pycharm64"]="PyCharm"
        m["jetbrains-studio"]="Android Studio"; m["studio64"]="Android Studio"; m["sublime_text"]="Sublime Text"; m["sublime text"]="Sublime Text"
        m["obs"]="OBS Studio"; m["obs64"]="OBS Studio"; m["com.obsproject.studio"]="OBS Studio"; m["vlc"]="VLC"; m["steam"]="Steam"
        m["facetime"]="FaceTime"; m["webex"]="Webex"; m["ciscowebexstart"]="Webex"; m["skype"]="Skype"
        m["org.gnome.texteditor"]="Text Editor"; m["gedit"]="Text Editor"; m["notepad"]="Notepad"; m["textedit"]="TextEdit"
        m["systemsettings"]="Settings"; m["gnome-control-center"]="Settings"; m["system settings"]="Settings"; m["system preferences"]="Settings"
        m["applicationframehost"]="Aplikasi Windows (UWP)"
        # Proses sistem/desktop yang bukan "aplikasi" — diabaikan
        split("gnome-shell,searchhost,searchapp,shellexperiencehost,startmenuexperiencehost,textinputhost,lockapp,logonui,loginwindow,screensaverengine,dock,systemuiserver,controlcenter,notificationcenter,windowmanager,nvidia share,desktop,xdg-desktop-portal-gnome,gjs,plasmashell,hydrabreak", ig, ",")
        for (i in ig) ign[ig[i]] = 1
    }
    {
        r = $0; sub(/\.[eE][xX][eE]$/, "", r); gsub(/^[ \t]+|[ \t]+$/, "", r); gsub(/\|/, "/", r)
        k = tolower(r)
        if (k == "" || (k in ign)) next
        out = (k in m) ? m[k] : toupper(substr(r, 1, 1)) substr(r, 2)
        if (out == "" || (tolower(out) in excl)) next
        print out
    }'
}

hb_in_set() { case $'\n'"$2"$'\n' in *$'\n'"$1"$'\n'*) return 0 ;; esac; return 1; }

# Status pelacakan (variabel di memori proses daemon)
APP_CUR=""; APP_CUR_ID=""; APP_CUR_START=0; APP_CUR_SAVED=0; APP_CUR_DAY=""
APP_SET=""; APP_SET_INIT=""; APP_MISS_PREV=""; APP_MEETING=""; APP_LOADED=""; APP_SEEN=0

# Status pelacak disimpan di app_state agar daemon yang restart (atau `daemon --once`) bisa melanjutkan.
hb_apps_state_load() {
    local now=$1 t set miss gap
    [[ -n $APP_LOADED ]] && return 0
    APP_LOADED=1
    t=$(hb_state_get app_tracker); set=$(hb_state_get app_set); miss=$(hb_state_get app_miss)
    gap=$(( ${APP_SAMPLE_SEC:-5} * 3 + 60 ))
    if [[ -n $t ]]; then
        IFS='|' read -r APP_CUR APP_CUR_ID APP_CUR_START APP_CUR_SAVED APP_CUR_DAY APP_SEEN <<< "$t"
        hb_is_int "$APP_SEEN" || APP_SEEN=0
        if (( now - APP_SEEN > gap )); then
            hb_apps_close "$APP_SEEN"                  # rentang lama berakhir saat terakhir terlihat
            set=""; miss=""                            # daftar aplikasi sudah basi
        fi
    fi
    if [[ -n $set ]]; then APP_SET=$(printf '%s' "$set" | tr '|' '\n'); APP_SET_INIT=1; fi
    APP_MISS_PREV=$(printf '%s' "$miss" | tr '|' '\n')
}

hb_apps_state_save() {
    local now=$1 t
    APP_SEEN=$now
    # Pemisah '|' (bukan karakter kontrol: sqlite3 ≥ 3.50 menampilkannya sebagai ^X)
    t="$APP_CUR|$APP_CUR_ID|$APP_CUR_START|$APP_CUR_SAVED|$APP_CUR_DAY|$now"
    hb_sql "INSERT INTO app_state(key,value) VALUES
              ('app_tracker',$(hb_q "$t")),
              ('app_set',$(hb_q "$(printf '%s' "$APP_SET" | tr '\n' '|')")),
              ('app_miss',$(hb_q "$(printf '%s' "$APP_MISS_PREV" | tr '\n' '|')"))
            ON CONFLICT(key) DO UPDATE SET value=excluded.value;"
}

hb_apps_open() {
    local now=$1 app=$2 title=$3
    APP_CUR_ID=$(hb_sql "INSERT INTO app_usage(app,title,started_at,ended_at,duration_sec)
        VALUES($(hb_q "$app"),$(hb_q "$title"),datetime($now,'unixepoch','localtime'),datetime($now,'unixepoch','localtime'),0);
        SELECT last_insert_rowid();")
    APP_CUR=$app; APP_CUR_START=$now; APP_CUR_SAVED=$now; APP_CUR_DAY=$(hb_today)
}

# hb_apps_close NOW [MUNDUR_DETIK] — akhiri rentang aktif
hb_apps_close() {
    local now=$1 back=${2:-0} end
    if [[ -n $APP_CUR_ID ]] && hb_is_int "$APP_CUR_ID"; then
        end=$((now - back)); (( end < APP_CUR_START )) && end=$APP_CUR_START
        hb_sql "UPDATE app_usage SET ended_at=datetime($end,'unixepoch','localtime'), duration_sec=$((end - APP_CUR_START))
                WHERE id=$APP_CUR_ID;"
    fi
    APP_CUR=""; APP_CUR_ID=""; APP_CUR_START=0
}

hb_apps_checkpoint() {
    local now=$1 title=$2 set_title=""
    [[ -n $title ]] && set_title=", title=$(hb_q "$title")"
    hb_sql "UPDATE app_usage SET ended_at=datetime($now,'unixepoch','localtime'), duration_sec=$((now - APP_CUR_START))$set_title
            WHERE id=$APP_CUR_ID;"
    APP_CUR_SAVED=$now
}

# Bandingkan daftar aplikasi terbuka dengan sampel sebelumnya → catat buka/tutup
hb_apps_open_close() {
    local now=$1 cur=$2 a sql="" keep="" miss="" ts
    [[ -n $cur ]] || return 0                       # sampel gagal/kosong: jangan dianggap semua ditutup
    if [[ -z $APP_SET_INIT ]]; then APP_SET=$cur; APP_SET_INIT=1; return 0; fi
    ts="datetime($now,'unixepoch','localtime')"
    while IFS= read -r a; do
        [[ -n $a ]] || continue
        if ! hb_in_set "$a" "$APP_SET"; then
            sql+="INSERT INTO app_events(app,event,created_at) VALUES($(hb_q "$a"),'open',$ts);"
            APP_SET+=$'\n'$a
        fi
    done <<< "$cur"
    while IFS= read -r a; do
        [[ -n $a ]] || continue
        if hb_in_set "$a" "$cur"; then keep+=$a$'\n'
        elif hb_in_set "$a" "$APP_MISS_PREV"; then
            sql+="INSERT INTO app_events(app,event,created_at) VALUES($(hb_q "$a"),'close',$ts);"
        else keep+=$a$'\n'; miss+=$a$'\n'; fi
    done <<< "$APP_SET"
    APP_SET=${keep%$'\n'}; APP_MISS_PREV=$miss
    [[ -n $sql ]] && hb_sql "BEGIN; $sql COMMIT;"
    return 0
}

# Kamera dijeda otomatis saat aplikasi rapat/rekam terbuka (kamera dipakai aplikasi lain)
hb_apps_meeting_check() {
    local cur pause a hit=0
    [[ $VISION_ENABLED == 1 && -n $VISION_PAUSE_APPS ]] || return 0
    pause=$(printf '%s' "$VISION_PAUSE_APPS" | tr ',' '\n' | sed 's/^ *//; s/ *$//' | tr 'A-Z' 'a-z')
    cur=$(printf '%s' "$1" | tr 'A-Z' 'a-z')
    while IFS= read -r a; do
        [[ -n $a ]] && hb_in_set "$a" "$pause" && hit=1
    done <<< "$cur"
    if [[ $hit != "$APP_MEETING" ]]; then
        APP_MEETING=$hit; hb_state_set vision_meeting "$hit"
        (( hit )) && hb_log "Aplikasi rapat terdeteksi — kamera dijeda"
    fi
}

# Satu sampel dari sensor. Argumen: NOW IDLE APP_MENTAH JUDUL DAFTAR(\x1e) TERKUNCI
hb_apps_sample() {
    local now=$1 idle=$2 raw=$3 title=$4 list=$5 locked=${6:-0} app="" cur today back=0
    hb_apps_state_load "$now"
    if [[ $APP_TRACKING != 1 ]]; then
        [[ -n $APP_CUR_ID ]] && { hb_apps_close "$now"; hb_apps_state_save "$now"; }
        return 0
    fi
    [[ $APP_TRACK_TITLES == 1 ]] || title=""
    title=${title:0:200}
    hb_is_int "$idle" || idle=-1
    if [[ $locked != 1 ]] && (( idle < IDLE_THRESHOLD_MIN * 60 )); then
        [[ -n $raw ]] && app=$(printf '%s\n' "$raw" | hb_app_norm)
    elif (( idle > 0 )); then
        back=$idle                                      # pengguna berhenti aktif sejak `idle` detik lalu
    fi
    today=$(hb_today)
    if [[ $app != "$APP_CUR" || ( -n $app && $today != "$APP_CUR_DAY" ) ]]; then
        hb_apps_close "$now" "$back"
        [[ -n $app ]] && hb_apps_open "$now" "$app" "$title"
    elif [[ -n $APP_CUR ]] && (( now - APP_CUR_SAVED >= 60 )); then
        hb_apps_checkpoint "$now" "$title"
    fi
    if [[ $locked != 1 ]]; then
        cur=$(printf '%s' "$list" | tr $'\x1e' '\n' | hb_app_norm | sort -u)
        hb_apps_open_close "$now" "$cur"
        hb_apps_meeting_check "$cur"
    fi
    hb_apps_state_save "$now"
}

# ── Ringkasan ─────────────────────────────────────────────────────
# Baris: app SEP fokus_detik SEP kali_fokus SEP dibuka SEP ditutup SEP pertama SEP terakhir
hb_apps_summary_sql() {
    local s=$1 e=$2 limit=${3:-1000}
    cat <<SQL
WITH u AS (
    SELECT app, SUM(duration_sec) AS sec, COUNT(*) AS n, MIN(started_at) AS first_at, MAX(ended_at) AS last_at
    FROM app_usage WHERE date(started_at) BETWEEN '$s' AND '$e' GROUP BY app
), ev AS (
    SELECT app, SUM(event='open') AS opens, SUM(event='close') AS closes
    FROM app_events WHERE date(created_at) BETWEEN '$s' AND '$e' GROUP BY app
), names AS (SELECT app FROM u UNION SELECT app FROM ev)
SELECT names.app AS app, COALESCE(u.sec,0) AS focus_sec, COALESCE(u.n,0) AS focus_count,
       COALESCE(ev.opens,0) AS opens, COALESCE(ev.closes,0) AS closes, u.first_at AS first_at, u.last_at AS last_at
FROM names LEFT JOIN u ON u.app = names.app LEFT JOIN ev ON ev.app = names.app
ORDER BY focus_sec DESC, opens DESC, names.app
LIMIT $limit
SQL
}

hb_apps_total_sec() {
    local v; v=$(hb_sql "SELECT COALESCE(SUM(duration_sec),0) FROM app_usage WHERE date(started_at) BETWEEN '$1' AND '$2';")
    echo "${v:-0}"
}

# Bagian laporan teks (dipakai laporan harian/mingguan/Telegram)
hb_apps_report_section() {
    local s=$1 e=$2 limit=${3:-5} app sec n op cl f l i=0 total
    total=$(hb_apps_total_sec "$s" "$e")
    (( total > 0 )) || [[ -n $(hb_sql "SELECT 1 FROM app_events WHERE date(created_at) BETWEEN '$s' AND '$e' LIMIT 1;") ]] || return 0
    echo
    echo "💻 Aplikasi (waktu di depan layar · $(hb_fmt_dur "$total") total):"
    while IFS="$HB_SEP" read -r app sec n op cl f l; do
        [[ -n $app ]] || continue
        i=$((i + 1))
        printf '  %d. %s — %s · fokus %dx · dibuka %dx · ditutup %dx\n' "$i" "$app" "$(hb_fmt_dur "$sec")" "$n" "$op" "$cl"
    done < <(hb_sql "$(hb_apps_summary_sql "$s" "$e" "$limit");")
}

# Laporan aplikasi lengkap (CLI `hydrabreak apps`)
hb_apps_report() {
    local period=${1:-daily} r s e title app sec n op cl f l total cnt w
    r=$(hb_period_range "$period" "${2:-}" "${3:-}") || return 1
    read -r s e title <<< "$r"
    total=$(hb_apps_total_sec "$s" "$e")
    cnt=$(hb_sql "SELECT COUNT(DISTINCT app) FROM app_usage WHERE date(started_at) BETWEEN '$s' AND '$e';")
    echo "💻 HydraBreak — Log Aplikasi"
    if [[ $s == "$e" ]]; then echo "$(hb_fmt_date_long "$s")"; else echo "$(hb_fmt_date_short "$s") – $(hb_fmt_date_short "$e")"; fi
    echo
    if [[ $APP_TRACKING != 1 ]]; then echo "(Pelacakan aplikasi dimatikan: APP_TRACKING=0)"; return 0; fi
    echo "Total waktu terlacak: $(hb_fmt_dur "$total") · ${cnt:-0} aplikasi"
    echo
    printf '  %-26s %9s %7s %7s %7s  %s\n' "APLIKASI" "WAKTU" "FOKUS" "BUKA" "TUTUP" "PORSI"
    while IFS="$HB_SEP" read -r app sec n op cl f l; do
        [[ -n $app ]] || continue
        w=$(hb_pct "$sec" "$total")
        printf '  %-26.26s %9s %6dx %6dx %6dx  %s %d%%\n' "$app" "$(hb_fmt_dur "$sec")" "$n" "$op" "$cl" "$(hb_bar "$w" 10)" "$w"
    done < <(hb_sql "$(hb_apps_summary_sql "$s" "$e" 30);")
    echo
    echo "FOKUS = berapa kali aplikasi menjadi jendela aktif · BUKA/TUTUP = aplikasi dijalankan/ditutup."
    echo "Waktu hanya dihitung saat kamu aktif (tidak idle, layar tidak terkunci)."
}

# Linimasa rentang aplikasi (CLI `hydrabreak apps log [tanggal]`)
hb_apps_timeline() {
    local d=${1:-$(hb_today)} st en app sec title
    hb_is_date "$d" || hb_die "Format tanggal harus YYYY-MM-DD"
    echo "🕒 Linimasa aplikasi — $(hb_fmt_date_long "$d")"
    echo
    while IFS="$HB_SEP" read -r st en app sec title; do
        [[ -n $st ]] || continue
        printf '  %s–%s  %-24.24s %8s  %s\n' "$st" "$en" "$app" "$(hb_fmt_dur "$sec")" "${title:0:50}"
    done < <(hb_sql "SELECT strftime('%H:%M',started_at), strftime('%H:%M',ended_at), app, duration_sec, COALESCE(title,'')
                     FROM app_usage WHERE date(started_at)='$d' AND duration_sec >= 5 ORDER BY started_at;")
    echo
    echo "Buka/tutup:"
    while IFS="$HB_SEP" read -r st app title; do
        [[ -n $st ]] || continue
        printf '  %s  %-6s %s\n' "$st" "$( [[ $title == open ]] && echo buka || echo tutup )" "$app"
    done < <(hb_sql "SELECT strftime('%H:%M',created_at), app, event FROM app_events WHERE date(created_at)='$d' ORDER BY created_at, id;")
}

# Ringkas untuk dashboard: "VS Code 2j 10m · Chrome 1j 05m · …"
hb_apps_top_line() {
    local d=${1:-$(hb_today)} n=${2:-3} app sec out=""
    while IFS="$HB_SEP" read -r app sec; do
        [[ -n $app ]] || continue
        out+="${out:+ · }$app $(hb_fmt_dur "$sec")"
    done < <(hb_sql "SELECT app, SUM(duration_sec) FROM app_usage WHERE date(started_at)='$d' GROUP BY app ORDER BY 2 DESC LIMIT $n;")
    printf '%s' "$out"
}
