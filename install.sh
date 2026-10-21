#!/usr/bin/env bash
# HydraBreak — installer untuk Linux (Ubuntu/Debian), macOS, dan Windows (Git Bash / WSL)
# Pemakaian: ./install.sh [-y] [--service] [--vision]
#   -y         pasang dependensi tanpa bertanya
#   --service  langsung aktifkan layanan latar belakang
#   --vision   sekalian pasang modul kamera (Python + MediaPipe)
set -o pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
YES=0; SERVICE=0; VISION=0
for a in "$@"; do
    case $a in
        -y|--yes) YES=1 ;; --service) SERVICE=1 ;; --vision) VISION=1 ;;
        *) echo "Opsi tidak dikenal: $a"; exit 1 ;;
    esac
done

say()  { printf '\033[36m›\033[0m %s\n' "$*"; }
ok()   { printf '\033[32m✔\033[0m %s\n' "$*"; }
warn() { printf '\033[33m!\033[0m %s\n' "$*"; }
ask()  { (( YES )) && return 0; printf '%s [Y/n] ' "$1"; read -r r; [[ -z $r || $r =~ ^[Yy] ]]; }
has()  { command -v "$1" >/dev/null 2>&1; }

case "$(uname -s)" in
    Darwin) OS=macos ;;
    MINGW*|MSYS*|CYGWIN*) OS=windows ;;
    *) if grep -qi microsoft /proc/version 2>/dev/null; then OS=wsl; else OS=linux; fi ;;
esac

echo
echo "  💧 HydraBreak installer — Drink. Move. Rest. Repeat.   ($OS)"
echo

# ── 1) Dependensi ─────────────────────────────────────────────────
need=()
has sqlite3 || { has python3 && python3 -c 'import sqlite3' 2>/dev/null; } || need+=(sqlite3)
has curl || need+=(curl)
has jq   || need+=(jq)

case $OS in
    linux|wsl)
        has zip || need+=(zip)
        [[ $OS == linux ]] && { has notify-send || need+=(libnotify-bin); }
        if (( ${#need[@]} )); then
            warn "Dependensi belum ada: ${need[*]}"
            if has apt-get && ask "Pasang dengan 'sudo apt install ${need[*]}'?"; then
                sudo apt-get update && sudo apt-get install -y "${need[@]}" || { warn "Gagal memasang dependensi"; exit 1; }
            else warn "Pasang manual lalu jalankan installer lagi."; exit 1; fi
        fi
        if [[ $OS == linux ]]; then
            if [[ ${XDG_SESSION_TYPE:-} == wayland && ${XDG_CURRENT_DESKTOP:-} == *GNOME* ]]; then
                say "Log aplikasi di GNOME Wayland butuh ekstensi 'Window Calls':"
                say "  https://extensions.gnome.org/extension/4724/window-calls/  (atau: gnome-extensions install)"
            else
                has xprop || say "Opsional (X11): sudo apt install x11-utils wmctrl  — untuk log aplikasi"
            fi
            has xprintidle || say "Opsional (X11 non-GNOME): sudo apt install xprintidle  — untuk deteksi idle"
        fi ;;
    macos)
        if (( ${#need[@]} )); then
            warn "Dependensi belum ada: ${need[*]}"
            if has brew && ask "Pasang dengan 'brew install ${need[*]}'?"; then
                brew install "${need[@]}" || { warn "Gagal memasang dependensi"; exit 1; }
            else warn "Pasang Homebrew (https://brew.sh) lalu: brew install ${need[*]}"; exit 1; fi
        fi
        has alerter || say "Opsional: brew install vjeantet/tap/alerter  — tombol Selesai/Tunda di notifikasi" ;;
    windows)
        if (( ${#need[@]} )); then
            warn "Dependensi belum ada: ${need[*]}"
            ids=()
            for d in "${need[@]}"; do
                case $d in sqlite3) ids+=(SQLite.SQLite) ;; jq) ids+=(jqlang.jq) ;; curl) ids+=(cURL.cURL) ;; esac
            done
            if has winget.exe && ask "Pasang dengan winget (${ids[*]})?"; then
                for i in "${ids[@]}"; do winget.exe install -e --id "$i" --accept-source-agreements --accept-package-agreements; done
                warn "Tutup lalu buka lagi Git Bash agar PATH baru terbaca, kemudian jalankan ./install.sh lagi."
                exit 0
            else
                warn "Pasang manual: winget install -e --id SQLite.SQLite ; winget install -e --id jqlang.jq"; exit 1
            fi
        fi ;;
esac
ok "Dependensi lengkap ($(has sqlite3 && echo 'sqlite3' || echo 'SQLite via Python'), curl, jq)"

# ── 2) Perintah `hydrabreak` ──────────────────────────────────────
# Wrapper kecil (bukan symlink) agar bekerja juga di Windows tanpa hak symlink.
chmod +x "$ROOT/bin/hydrabreak" "$ROOT/install.sh" "$ROOT/uninstall.sh" "$ROOT/tests/"*.sh 2>/dev/null
if [[ $OS == windows ]]; then BIN_DIR="$HOME/bin"; else BIN_DIR="$HOME/.local/bin"; fi
mkdir -p "$BIN_DIR"
rm -f "$BIN_DIR/hydrabreak"
printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$ROOT/bin/hydrabreak" > "$BIN_DIR/hydrabreak"
chmod +x "$BIN_DIR/hydrabreak"
ok "Perintah terpasang: $BIN_DIR/hydrabreak"
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) rc="$HOME/.bashrc"; [[ $OS == macos ]] && rc="$HOME/.zshrc"
       warn "$BIN_DIR belum ada di PATH. Tambahkan ke $rc:"
       echo "      export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac

# ── 3) Config & database ──────────────────────────────────────────
"$ROOT/bin/hydrabreak" init

# ── 4) Launcher aplikasi ──────────────────────────────────────────
case $OS in
    linux)
        app_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"; mkdir -p "$app_dir"
        sed "s|@HB_BIN@|$ROOT/bin/hydrabreak|g" "$ROOT/share/hydrabreak.desktop" > "$app_dir/hydrabreak.desktop"
        ok "Launcher dibuat: $app_dir/hydrabreak.desktop" ;;
    macos)
        mkdir -p "$HOME/Applications"
        printf '#!/bin/bash\nexec "%s" tui\n' "$ROOT/bin/hydrabreak" > "$HOME/Applications/HydraBreak.command"
        chmod +x "$HOME/Applications/HydraBreak.command"
        ok "Launcher dibuat: ~/Applications/HydraBreak.command (klik dua kali → Terminal)" ;;
    windows)
        start_menu="$(cygpath -u "$APPDATA")/Microsoft/Windows/Start Menu/Programs"
        if [[ -d $start_menu ]]; then
            printf '@echo off\r\nstart "" "%s" -c "\x27%s\x27 tui"\r\n' "$(cygpath -w /)git-bash.exe" "$ROOT/bin/hydrabreak" > "$start_menu/HydraBreak.bat"
            ok "Launcher dibuat di Start Menu: HydraBreak"
        fi ;;
esac

# ── 5) Layanan latar belakang ─────────────────────────────────────
if (( SERVICE )) || ask "Aktifkan pengingat & log aplikasi di latar belakang (otomatis saat login)?"; then
    "$ROOT/bin/hydrabreak" install-service
else
    say "Nanti bisa diaktifkan dengan: hydrabreak install-service"
fi

# ── 6) Kamera (opsional) ──────────────────────────────────────────
if (( VISION )); then
    "$ROOT/bin/hydrabreak" vision setup
else
    say "Opsional — pemantauan postur/mata via kamera: hydrabreak vision setup"
fi

echo
ok "Selesai! Langkah berikutnya:"
echo "    hydrabreak                  # buka TUI"
echo "    hydrabreak telegram setup   # hubungkan bot Telegram (opsional)"
echo "    hydrabreak vision setup     # pasang modul kamera (opsional)"
echo "    hydrabreak doctor           # cek lingkungan"
echo
