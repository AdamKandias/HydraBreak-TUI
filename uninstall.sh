#!/usr/bin/env bash
# HydraBreak — uninstaller (Linux, macOS, Windows). Data & config dipertahankan kecuali --purge.
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
"$ROOT/bin/hydrabreak" uninstall-service 2>/dev/null
rm -f "$HOME/.local/bin/hydrabreak" "$HOME/bin/hydrabreak" \
      "${XDG_DATA_HOME:-$HOME/.local/share}/applications/hydrabreak.desktop" \
      "$HOME/Applications/HydraBreak.command"
[[ -n ${APPDATA:-} ]] && command -v cygpath >/dev/null && \
    rm -f "$(cygpath -u "$APPDATA")/Microsoft/Windows/Start Menu/Programs/HydraBreak.bat"
echo "✔ Perintah, launcher & layanan dihapus."
data="${XDG_DATA_HOME:-$HOME/.local/share}/hydrabreak"
if [[ ${1:-} == --purge ]]; then
    rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/hydrabreak" "$data"
    echo "✔ Config, database, ekspor, dan modul kamera dihapus."
else
    echo "  Data tetap ada di $data (hapus dengan: ./uninstall.sh --purge)"
fi
