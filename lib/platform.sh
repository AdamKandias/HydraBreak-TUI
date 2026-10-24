# shellcheck shell=bash
# HydraBreak — lapisan platform: Linux, macOS, Windows (Git Bash / MSYS2) dan WSL.
# Semua hal yang berbeda antar-OS dikumpulkan di sini: notifikasi, deteksi idle,
# aplikasi aktif, path, dan layanan latar belakang (systemd / launchd / Startup).

case "$(uname -s 2>/dev/null)" in
    Darwin) HB_OS=macos ;;
    MINGW*|MSYS*|CYGWIN*) HB_OS=windows ;;
    Linux)
        if grep -qi microsoft /proc/version 2>/dev/null; then HB_OS=wsl; else HB_OS=linux; fi ;;
    *) HB_OS=linux ;;
esac
HB_OS=${HB_OS_OVERRIDE:-$HB_OS}

hb_os_label() {
    case $HB_OS in
        macos) echo "macOS $(sw_vers -productVersion 2>/dev/null)" ;;
        windows) echo "Windows (Git Bash/MSYS2)" ;;
        wsl) echo "Windows (WSL: ${WSL_DISTRO_NAME:-Linux})" ;;
        *) local d=""; [[ -r /etc/os-release ]] && d=$(. /etc/os-release && echo "$PRETTY_NAME")
           echo "Linux${d:+ ($d)} · ${XDG_SESSION_TYPE:-?}/${XDG_CURRENT_DESKTOP:-?}" ;;
    esac
}
hb_is_windowsish() { [[ $HB_OS == windows || $HB_OS == wsl ]]; }

# sqlite3.exe & jq.exe di Windows mencetak CRLF — buang \r agar aritmetika bash aman.
if [[ $HB_OS == windows ]]; then
    if type -P sqlite3 >/dev/null 2>&1; then
        sqlite3() { command sqlite3 "$@" | tr -d '\r'; return "${PIPESTATUS[0]}"; }
    fi
    if type -P jq >/dev/null 2>&1; then
        jq() { command jq "$@" | tr -d '\r'; return "${PIPESTATUS[0]}"; }
    fi
fi

# Path POSIX → path yang dimengerti program Windows (PowerShell, curl.exe, wscript)
hb_native_path() {
    case $HB_OS in
        windows) cygpath -w "$1" 2>/dev/null || printf '%s' "$1" ;;
        wsl) wslpath -w "$1" 2>/dev/null || printf '%s' "$1" ;;
        *) printf '%s' "$1" ;;
    esac
}

hb_powershell() {
    local ps=powershell.exe
    hb_has "$ps" || ps=powershell
    MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "$ps" -NoProfile -NonInteractive -ExecutionPolicy Bypass "$@"
}

# Buka file/folder dengan aplikasi bawaan OS
hb_open() {
    case $HB_OS in
        macos) open "$1" ;;
        windows) start "" "$(hb_native_path "$1")" ;;
        wsl) explorer.exe "$(hb_native_path "$1")" ;;
        *) xdg-open "$1" >/dev/null 2>&1 & ;;
    esac
}

# ── Notifikasi ────────────────────────────────────────────────────
hb_notify_supports_actions() {
    if [[ -z ${HB_NOTIFY_ACTIONS:-} ]]; then
        HB_NOTIFY_ACTIONS=0
        case $HB_OS in
            linux) notify-send --help 2>&1 | grep -q -- '--action' && HB_NOTIFY_ACTIONS=1 ;;
            macos) hb_has alerter && HB_NOTIFY_ACTIONS=1 ;;
        esac
    fi
    [[ $HB_NOTIFY_ACTIONS == 1 ]]
}

hb_notify_backend() {
    case $HB_OS in
        linux) if hb_has notify-send; then
                   hb_notify_supports_actions && echo "notify-send (dengan tombol aksi)" || echo "notify-send"
               else echo "tidak ada (sudo apt install libnotify-bin)"; fi ;;
        macos) hb_has alerter && echo "alerter (dengan tombol aksi)" || echo "Notification Center (osascript)" ;;
        *) echo "Windows Toast (PowerShell)" ;;
    esac
}

hb_play_sound() {
    [[ $NOTIFY_SOUND == 1 ]] || return 0
    case $HB_OS in
        macos) hb_has afplay && afplay /System/Library/Sounds/Glass.aiff >/dev/null 2>&1 & ;;
        linux)
            local f=/usr/share/sounds/freedesktop/stereo/message.oga
            if hb_has canberra-gtk-play; then canberra-gtk-play -i message >/dev/null 2>&1 &
            elif hb_has paplay && [[ -f $f ]]; then paplay "$f" >/dev/null 2>&1 &
            fi ;;
    esac
}

# Jalankan aksi tombol notifikasi (Selesai / Tunda / Lewati) lewat CLI
hb_notify_action() {
    local act=$1 type=$2
    case $act in
        done)   HB_SOURCE=notify "$HB_BIN" done "$type" >/dev/null 2>&1 ;;
        snooze) HB_SOURCE=notify "$HB_BIN" snooze "$type" >/dev/null 2>&1 ;;
        skip)   HB_SOURCE=notify "$HB_BIN" skip "$type" >/dev/null 2>&1 ;;
    esac
}

# hb_notify TITLE BODY [REMINDER_TYPE]
hb_notify() {
    local title=$1 body=$2 type=${3:-} actions=0
    [[ $DESKTOP_NOTIFY == 1 ]] || return 0
    hb_play_sound
    [[ -n $type && $type != longwork && $type != focus_done && $type != vision ]] && hb_notify_supports_actions && actions=1
    case $HB_OS in
        linux)
            if ! hb_has notify-send; then printf '\a[HydraBreak] %s — %s\n' "$title" "$body"; return; fi
            if (( actions )); then
                (
                    local act tm=""
                    hb_has timeout && tm="timeout 900"
                    act=$($tm notify-send -a HydraBreak -i dialog-information -u normal \
                            --action=done="✔ Selesai" --action=snooze="⏰ Tunda ${SNOOZE_MIN}m" --action=skip="Lewati" \
                            --wait "$title" "$body" 2>/dev/null)
                    hb_notify_action "$act" "$type"
                ) &
            else
                notify-send -a HydraBreak -i dialog-information "$title" "$body" 2>/dev/null || true
            fi ;;
        macos)
            if (( actions )); then
                (
                    local act
                    act=$(alerter -title "$title" -message "$body" -actions "Selesai,Tunda ${SNOOZE_MIN}m" \
                                  -closeLabel "Lewati" -timeout 900 -group "hydrabreak-$type" 2>/dev/null)
                    case $act in Selesai) act=done ;; Tunda*) act=snooze ;; Lewati) act=skip ;; *) act="" ;; esac
                    hb_notify_action "$act" "$type"
                ) &
            else
                local t=${title//\\/\\\\} b=${body//\\/\\\\}
                t=${t//\"/\\\"}; b=${b//\"/\\\"}
                osascript -e "display notification \"$b\" with title \"$t\"" >/dev/null 2>&1 || true
            fi ;;
        windows|wsl)
            HB_TITLE="$title" HB_BODY="$body" WSLENV="HB_TITLE/u:HB_BODY/u${WSLENV:+:$WSLENV}" \
                hb_powershell -File "$(hb_native_path "$HB_ROOT/platform/windows/notify.ps1")" >/dev/null 2>&1 & ;;
    esac
}

# ── Deteksi idle ──────────────────────────────────────────────────
# Detik sejak input terakhir (keyboard/mouse), atau -1 bila tidak diketahui.
# Hanya DURASI idle yang dibaca — isi ketikan tidak pernah dibaca.
hb_idle_seconds() {
    if [[ -n ${HB_IDLE_OVERRIDE:-} ]]; then echo "$HB_IDLE_OVERRIDE"; return; fi
    [[ $IDLE_DETECTION == 1 ]] || { echo -1; return; }
    local v
    case $HB_OS in
        macos)
            v=$(ioreg -c IOHIDSystem 2>/dev/null | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}')
            hb_is_int "$v" && { echo "$v"; return; } ;;
        windows|wsl)
            v=$(hb_powershell -File "$(hb_native_path "$HB_ROOT/platform/windows/sensor.ps1")" -Once 2>/dev/null | tr -d '\r' | head -1)
            v=${v%%"$HB_SEP"*}
            hb_is_int "$v" && { echo "$v"; return; } ;;
        *)
            if hb_has gdbus; then
                v=$(gdbus call --session --dest org.gnome.Mutter.IdleMonitor \
                      --object-path /org/gnome/Mutter/IdleMonitor/Core \
                      --method org.gnome.Mutter.IdleMonitor.GetIdletime 2>/dev/null | sed -n 's/.*uint64 \([0-9][0-9]*\).*/\1/p')
                [[ -n $v ]] && { echo $((v / 1000)); return; }
            fi
            if hb_has xprintidle && [[ -n ${DISPLAY:-} ]]; then
                v=$(xprintidle 2>/dev/null)
                hb_is_int "$v" && { echo $((v / 1000)); return; }
            fi ;;
    esac
    echo -1
}

hb_idle_method() {
    case $HB_OS in
        macos) echo "ioreg HIDIdleTime" ;;
        windows|wsl) echo "Win32 GetLastInputInfo (PowerShell)" ;;
        *)
            if hb_has gdbus && gdbus call --session --dest org.gnome.Mutter.IdleMonitor \
                --object-path /org/gnome/Mutter/IdleMonitor/Core \
                --method org.gnome.Mutter.IdleMonitor.GetIdletime >/dev/null 2>&1; then echo "GNOME Mutter IdleMonitor (D-Bus)"
            elif hb_has xprintidle && [[ -n ${DISPLAY:-} ]] && xprintidle >/dev/null 2>&1; then echo "xprintidle (X11)"
            else echo "tidak tersedia — waktu sesi dianggap aktif"; fi ;;
    esac
}

# ── Aplikasi aktif & daftar aplikasi terbuka ─────────────────────
# hb_sample_window → mengisi S_APP (aplikasi di depan), S_TITLE (judul jendela,
# hanya bila APP_TRACK_TITLES=1), S_APPS (daftar aplikasi terbuka, satu per baris),
# S_LOCKED (1 bila layar terkunci).
HB_GNOME_WINCALLS=""

hb_gnome_wincalls() {
    gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell/Extensions/Windows \
        --method "org.gnome.Shell.Extensions.Windows.$1" "${@:2}" 2>/dev/null
}

hb_sample_window_linux() {
    local raw json id
    # Layar terkunci (GNOME)
    if hb_has gdbus; then
        raw=$(gdbus call --session --dest org.gnome.ScreenSaver --object-path /org/gnome/ScreenSaver \
                --method org.gnome.ScreenSaver.GetActive 2>/dev/null)
        [[ $raw == *true* ]] && { S_LOCKED=1; return; }
    fi
    # 1) GNOME Wayland/X11 — ekstensi "Window Calls" (D-Bus)
    if [[ -z $HB_GNOME_WINCALLS ]]; then
        HB_GNOME_WINCALLS=0
        hb_has gdbus && hb_has jq && [[ -n $(hb_gnome_wincalls List) ]] && HB_GNOME_WINCALLS=1
    fi
    if [[ $HB_GNOME_WINCALLS == 1 ]]; then
        raw=$(hb_gnome_wincalls List)
        json=${raw#\(\'}; json=${json%\',\)}
        S_APP=$(printf '%s' "$json" | jq -r '[.[] | select(.focus == true)][0].wm_class // empty' 2>/dev/null)
        S_APPS=$(printf '%s' "$json" | jq -r '.[] | select((.window_type // 0) == 0) | .wm_class // empty' 2>/dev/null | sort -u)
        if [[ $APP_TRACK_TITLES == 1 ]]; then
            id=$(printf '%s' "$json" | jq -r '[.[] | select(.focus == true)][0].id // empty' 2>/dev/null)
            if [[ -n $id ]]; then
                S_TITLE=$(hb_gnome_wincalls GetTitle "$id")
                S_TITLE=${S_TITLE#\(\'}; S_TITLE=${S_TITLE%\',\)}
            fi
        fi
        return
    fi
    # 2) X11 — xprop (+ wmctrl bila ada)
    if [[ -n ${DISPLAY:-} && ${XDG_SESSION_TYPE:-x11} != wayland ]] && hb_has xprop; then
        id=$(xprop -root _NET_ACTIVE_WINDOW 2>/dev/null | awk '{print $NF}')
        if [[ -n $id && $id != 0x0 ]]; then
            S_APP=$(xprop -id "$id" WM_CLASS 2>/dev/null | awk -F'"' '{print $4}')
            [[ $APP_TRACK_TITLES == 1 ]] && S_TITLE=$(xprop -id "$id" _NET_WM_NAME 2>/dev/null | sed -n 's/^[^"]*"\(.*\)"$/\1/p')
        fi
        if hb_has wmctrl; then
            S_APPS=$(wmctrl -lx 2>/dev/null | awk '{split($3, c, "."); print c[length(c)]}' | sort -u)
        else
            local w
            S_APPS=$(for w in $(xprop -root _NET_CLIENT_LIST 2>/dev/null | sed 's/.*# //; s/,//g'); do
                         xprop -id "$w" WM_CLASS 2>/dev/null | awk -F'"' '{print $4}'
                     done | sort -u)
        fi
        return
    fi
    # 3) KDE Wayland — kdotool
    if hb_has kdotool; then
        S_APP=$(kdotool getactivewindow getwindowclassname 2>/dev/null)
        [[ $APP_TRACK_TITLES == 1 ]] && S_TITLE=$(kdotool getactivewindow getwindowname 2>/dev/null)
    fi
}

hb_sample_window_macos() {
    local asn lrm=$'\xe2\x80\x8e'
    asn=$(lsappinfo front 2>/dev/null)
    S_APP=$(lsappinfo info -only name "$asn" 2>/dev/null | sed -n 's/^"LSDisplayName"="\(.*\)"$/\1/p')
    S_APP=${S_APP//$lrm/}
    S_APPS=$(lsappinfo visibleProcessList 2>/dev/null | tr ' ' '\n' | sed -n 's/^ASN:[^"]*"\(.*\)":$/\1/p' | tr '_' ' ' | sed "s/$lrm//g" | sort -u)
    case $S_APP in loginwindow|ScreenSaverEngine) S_LOCKED=1 ;; esac
    if [[ $APP_TRACK_TITLES == 1 && -n $S_APP ]]; then
        # Butuh izin Accessibility untuk Terminal/HydraBreak
        S_TITLE=$(osascript -e 'tell application "System Events" to tell (first application process whose frontmost is true) to get name of front window' 2>/dev/null)
    fi
}

hb_sample_window() {
    S_APP=""; S_TITLE=""; S_APPS=""; S_LOCKED=0
    if [[ -n ${HB_APP_OVERRIDE:-} ]]; then          # untuk pengujian: "AppAktif|App1,App2"
        S_APP=${HB_APP_OVERRIDE%%|*}
        [[ $HB_APP_OVERRIDE == *"|"* ]] && S_APPS=$(printf '%s' "${HB_APP_OVERRIDE#*|}" | tr ',' '\n')
        return
    fi
    case $HB_OS in
        macos) hb_sample_window_macos ;;
        linux) hb_sample_window_linux ;;
    esac
}

# Aplikasi di depan saat ini (nama mentah) — untuk doctor/status
hb_current_app() {
    if hb_is_windowsish && [[ -z ${HB_APP_OVERRIDE:-} ]]; then
        local line; line=$(hb_powershell -File "$(hb_native_path "$HB_ROOT/platform/windows/sensor.ps1")" -Once 2>/dev/null | tr -d '\r')
        line=${line#*"$HB_SEP"}; printf '%s' "${line%%"$HB_SEP"*}"
    else
        hb_sample_window; printf '%s' "$S_APP"
    fi
}

hb_app_method() {
    case $HB_OS in
        macos) echo "lsappinfo (tanpa izin khusus; judul jendela butuh izin Accessibility)" ;;
        windows|wsl) echo "Win32 GetForegroundWindow + Get-Process (PowerShell)" ;;
        *)
            HB_GNOME_WINCALLS=""
            hb_sample_window_linux
            if [[ $HB_GNOME_WINCALLS == 1 ]]; then echo "GNOME ekstensi Window Calls (D-Bus)"
            elif [[ -n ${DISPLAY:-} && ${XDG_SESSION_TYPE:-x11} != wayland ]] && hb_has xprop; then echo "xprop (X11)$(hb_has wmctrl && echo ' + wmctrl')"
            elif hb_has kdotool; then echo "kdotool (KDE)"
            elif [[ ${XDG_SESSION_TYPE:-} == wayland ]]; then echo "tidak tersedia — di GNOME Wayland pasang ekstensi 'Window Calls'"
            else echo "tidak tersedia"; fi ;;
    esac
}

# Aliran sensor: satu baris per sampel → idle SEP app SEP title SEP apps (dipisah \x1e) SEP locked
# Windows/WSL memakai satu proses PowerShell yang terus berjalan (hemat CPU).
hb_sensor_stream() {
    local interval=${1:-5} idle apps
    local parent=${HB_DAEMON_PID:-$$}
    if hb_is_windowsish && [[ -z ${HB_IDLE_OVERRIDE:-} ]]; then
        while kill -0 "$parent" 2>/dev/null; do
            hb_powershell -File "$(hb_native_path "$HB_ROOT/platform/windows/sensor.ps1")" \
                -Interval "$interval" -Titles "${APP_TRACK_TITLES:-0}" 2>/dev/null
            sleep 5
        done
        return
    fi
    while kill -0 "$parent" 2>/dev/null; do
        idle=$(hb_idle_seconds)
        if [[ $APP_TRACKING == 1 ]]; then hb_sample_window; else S_APP=""; S_TITLE=""; S_APPS=""; S_LOCKED=0; fi
        apps=$(printf '%s' "$S_APPS" | tr '\n' $'\x1e')
        printf '%s\x1f%s\x1f%s\x1f%s\x1f%s\n' "$idle" "$S_APP" "${S_TITLE//$'\n'/ }" "$apps" "$S_LOCKED" || return
        sleep "$interval"
    done
}

# ── Layanan latar belakang ────────────────────────────────────────
# Nama layanan: daemon | telegram | vision
hb_service_cmd() {
    case $1 in daemon) echo "daemon" ;; telegram) echo "bot" ;; vision) echo "vision run" ;; esac
}
hb_service_backend() {
    case $HB_OS in
        macos) echo launchd ;;
        windows|wsl) echo startup ;;
        *) hb_has systemctl && echo systemd || echo manual ;;
    esac
}
hb_systemd_dir() { echo "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"; }
hb_launchd_plist() { echo "$HOME/Library/LaunchAgents/com.hydrabreak.$1.plist"; }
hb_startup_dir() {
    local a
    if [[ $HB_OS == windows ]]; then a=$(cygpath -u "$APPDATA" 2>/dev/null)
    else a=$(wslpath -u "$(cmd.exe /c 'echo %APPDATA%' 2>/dev/null | tr -d '\r')" 2>/dev/null); fi
    echo "$a/Microsoft/Windows/Start Menu/Programs/Startup"
}

hb_service_pid() {
    local f="$HB_RUN_DIR/$1.pid" p
    p=$(cat "$f" 2>/dev/null)
    [[ -n $p ]] && kill -0 "$p" 2>/dev/null && echo "$p"
}

hb_service_install() {
    local name=$1 cmd log
    cmd=$(hb_service_cmd "$name")
    mkdir -p "$HB_DATA_DIR/logs"
    log="$HB_DATA_DIR/logs/$name.log"
    case $(hb_service_backend) in
        systemd)
            local dir; dir=$(hb_systemd_dir); mkdir -p "$dir"
            sed -e "s|@HB_BIN@|$HB_BIN|g" -e "s|@HB_ROOT@|$HB_ROOT|g" \
                "$HB_ROOT/systemd/hydrabreak-$name.service" > "$dir/hydrabreak-$name.service"
            systemctl --user import-environment DISPLAY WAYLAND_DISPLAY XAUTHORITY DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR XDG_SESSION_TYPE 2>/dev/null || true
            systemctl --user daemon-reload
            systemctl --user enable "hydrabreak-$name.service" >/dev/null 2>&1
            systemctl --user restart "hydrabreak-$name.service" ;;
        launchd)
            local plist label="com.hydrabreak.$name" args="" a
            plist=$(hb_launchd_plist "$name"); mkdir -p "$(dirname "$plist")"
            for a in /bin/bash "$HB_BIN" $cmd; do args+="        <string>$(hb_xml_esc "$a")</string>"$'\n'; done
            cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$label</string>
    <key>ProgramArguments</key>
    <array>
$args    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.local/bin</string>
        <key>HB_SOURCE</key><string>$name</string>
$([[ -n ${HYDRABREAK_HOME:-} ]] && printf '        <key>HYDRABREAK_HOME</key><string>%s</string>' "$(hb_xml_esc "$HYDRABREAK_HOME")")
    </dict>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
    <key>ThrottleInterval</key><integer>15</integer>
    <key>ProcessType</key><string>Interactive</string>
    <key>StandardOutPath</key><string>$(hb_xml_esc "$log")</string>
    <key>StandardErrorPath</key><string>$(hb_xml_esc "$log")</string>
</dict>
</plist>
PLIST
            hb_launchd_load "$label" "$plist" ;;
        startup)
            # Skrip VBS di folder Startup: berjalan saat login tanpa jendela & tanpa hak admin.
            local dir vbs run envp=""
            dir=$(hb_startup_dir); [[ -d $dir ]] || hb_die "Folder Startup Windows tidak ditemukan: $dir"
            vbs="$dir/HydraBreak-$name.vbs"
            [[ -n ${HYDRABREAK_HOME:-} ]] && envp="HYDRABREAK_HOME='$HYDRABREAK_HOME' "
            if [[ $HB_OS == windows ]]; then
                run="\"\"$(cygpath -w "$(type -P bash)")\"\" -lc \"\"$envp'$HB_BIN' $cmd >> '$log' 2>&1\"\""
            else
                run="wsl.exe -d $WSL_DISTRO_NAME -e bash -lc \"\"$envp'$HB_BIN' $cmd >> '$log' 2>&1\"\""
            fi
            printf 'Set sh = CreateObject("WScript.Shell")\r\nsh.Run "%s", 0, False\r\n' "$run" > "$vbs"
            hb_service_stop "$name"
            MSYS_NO_PATHCONV=1 wscript.exe "$(hb_native_path "$vbs")" ;;
        manual)
            hb_warn "Tidak ada systemd. Menjalankan '$name' di latar belakang (tidak otomatis saat login)."
            nohup "$HB_BIN" $cmd >> "$log" 2>&1 & ;;
    esac
}

# launchctl bootout bersifat asinkron: tunggu sampai benar-benar hilang sebelum bootstrap,
# lalu verifikasi. Tanpa ini bootstrap gagal ("Bootstrap failed: 5: Input/output error").
hb_launchd_loaded() { launchctl print "gui/$(id -u)/$1" >/dev/null 2>&1; }
hb_launchd_unload() {
    local label=$1 i
    hb_launchd_loaded "$label" || return 0
    launchctl bootout "gui/$(id -u)/$label" >/dev/null 2>&1
    for ((i = 0; i < 50; i++)); do hb_launchd_loaded "$label" || return 0; sleep 0.2; done
    return 1
}
hb_launchd_load() {
    local label=$1 plist=$2 i err=""
    hb_launchd_unload "$label"
    launchctl enable "gui/$(id -u)/$label" >/dev/null 2>&1
    for ((i = 0; i < 5; i++)); do
        err=$(launchctl bootstrap "gui/$(id -u)" "$plist" 2>&1) && break
        hb_launchd_loaded "$label" && break
        sleep 1
    done
    if ! hb_launchd_loaded "$label"; then
        launchctl load -w "$plist" >/dev/null 2>&1
        hb_launchd_loaded "$label" || { hb_warn "launchd gagal memuat $label: ${err:-tidak diketahui}"; return 1; }
    fi
    launchctl kickstart "gui/$(id -u)/$label" >/dev/null 2>&1
    return 0
}

hb_service_stop() {
    local name=$1 pid
    case $(hb_service_backend) in
        systemd) systemctl --user stop "hydrabreak-$name.service" 2>/dev/null ;;
        launchd) hb_launchd_unload "com.hydrabreak.$name" \
                    || launchctl unload "$(hb_launchd_plist "$name")" >/dev/null 2>&1 ;;
    esac
    pid=$(hb_service_pid "$name") && kill "$pid" 2>/dev/null
    return 0
}

hb_service_uninstall() {
    local name=$1
    hb_service_stop "$name"
    case $(hb_service_backend) in
        systemd) systemctl --user disable "hydrabreak-$name.service" >/dev/null 2>&1
                 rm -f "$(hb_systemd_dir)/hydrabreak-$name.service"
                 systemctl --user daemon-reload ;;
        launchd) rm -f "$(hb_launchd_plist "$name")" ;;
        startup) rm -f "$(hb_startup_dir)/HydraBreak-$name.vbs" ;;
    esac
}

hb_service_installed() {
    case $(hb_service_backend) in
        systemd) [[ -f $(hb_systemd_dir)/hydrabreak-$1.service ]] ;;
        launchd) [[ -f $(hb_launchd_plist "$1") ]] ;;
        startup) [[ -f "$(hb_startup_dir)/HydraBreak-$1.vbs" ]] ;;
        *) return 1 ;;
    esac
}

hb_service_logs() {
    local name=${1:-daemon}
    if [[ $(hb_service_backend) == systemd ]]; then
        journalctl --user -u "hydrabreak-$name.service" -n 50 -f
    else
        local f="$HB_DATA_DIR/logs/$name.log"
        [[ -f $f ]] || hb_die "Belum ada log: $f"
        tail -n 50 -f "$f"
    fi
}
