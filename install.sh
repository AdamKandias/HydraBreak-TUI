#!/usr/bin/env bash
# HydraBreak — installer untuk Ubuntu/Debian
# Pemakaian: ./install.sh [-y] [--service]
#   -y         pasang dependensi tanpa bertanya
#   --service  langsung aktifkan systemd --user service
set -o pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BIN_DIR="$HOME/.local/bin"
APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
YES=0; SERVICE=0
for a in "$@"; do
    case $a in -y|--yes) YES=1 ;; --service) SERVICE=1 ;; *) echo "Opsi tidak dikenal: $a"; exit 1 ;; esac
done

say()  { printf '\033[36m›\033[0m %s\n' "$*"; }
ok()   { printf '\033[32m✔\033[0m %s\n' "$*"; }
warn() { printf '\033[33m!\033[0m %s\n' "$*"; }
ask()  { (( YES )) && return 0; printf '%s [Y/n] ' "$1"; read -r r; [[ -z $r || $r =~ ^[Yy] ]]; }

echo
echo "  💧 HydraBreak installer — Drink. Move. Rest. Repeat."
echo

# 1) Dependensi
need=()
if ! command -v sqlite3 >/dev/null; then
    command -v python3 >/dev/null && python3 -c 'import sqlite3' 2>/dev/null || need+=(python3)
fi
command -v curl        >/dev/null || need+=(curl)
command -v jq          >/dev/null || need+=(jq)
command -v zip         >/dev/null || need+=(zip)
command -v notify-send >/dev/null || need+=(libnotify-bin)
if (( ${#need[@]} )); then
    warn "Dependensi belum ada: ${need[*]}"
    if command -v apt-get >/dev/null && ask "Pasang dengan 'sudo apt install ${need[*]}'?"; then
        sudo apt-get update && sudo apt-get install -y "${need[@]}" || { warn "Gagal memasang dependensi"; exit 1; }
    else
        warn "Pasang manual lalu jalankan installer lagi."; exit 1
    fi
fi
if command -v sqlite3 >/dev/null; then db_backend="sqlite3 CLI"; else db_backend="Python sqlite3"; fi
ok "Dependensi lengkap (database: $db_backend; curl, jq, zip, notify-send)"
command -v xprintidle >/dev/null || say "Opsional (X11 non-GNOME): sudo apt install xprintidle  — untuk deteksi idle"

# 2) Executable & symlink
chmod +x "$ROOT/bin/hydrabreak" "$ROOT/install.sh" "$ROOT/uninstall.sh" "$ROOT/tests/"*.sh 2>/dev/null
mkdir -p "$BIN_DIR"
ln -sf "$ROOT/bin/hydrabreak" "$BIN_DIR/hydrabreak"
ok "Perintah terpasang: $BIN_DIR/hydrabreak"
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) warn "$BIN_DIR belum ada di PATH. Tambahkan ke ~/.bashrc:"
       echo '      export PATH="$HOME/.local/bin:$PATH"' ;;
esac

# 3) Config & database
"$ROOT/bin/hydrabreak" init

# 4) Launcher aplikasi (menu GNOME)
mkdir -p "$APP_DIR"
sed "s|@HB_BIN@|$ROOT/bin/hydrabreak|g" "$ROOT/share/hydrabreak.desktop" > "$APP_DIR/hydrabreak.desktop"
ok "Launcher dibuat: $APP_DIR/hydrabreak.desktop"

# 5) Layanan latar belakang
if command -v systemctl >/dev/null; then
    if (( SERVICE )) || ask "Aktifkan daemon pengingat (systemd --user) sekarang?"; then
        "$ROOT/bin/hydrabreak" install-service
    else
        say "Nanti bisa diaktifkan dengan: hydrabreak install-service"
    fi
fi

echo
ok "Selesai! Langkah berikutnya:"
echo "    hydrabreak                  # buka TUI"
echo "    hydrabreak telegram setup   # hubungkan bot Telegram (opsional)"
echo "    hydrabreak doctor           # cek lingkungan"
echo
