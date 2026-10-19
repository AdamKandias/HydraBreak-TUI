#!/usr/bin/env bash
# HydraBreak — uninstaller. Data & config dipertahankan kecuali --purge.
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
command -v systemctl >/dev/null && "$ROOT/bin/hydrabreak" uninstall-service
rm -f "$HOME/.local/bin/hydrabreak" "${XDG_DATA_HOME:-$HOME/.local/share}/applications/hydrabreak.desktop"
echo "✔ Perintah & launcher dihapus."
if [[ ${1:-} == --purge ]]; then
    rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/hydrabreak" "${XDG_DATA_HOME:-$HOME/.local/share}/hydrabreak"
    echo "✔ Config, database, dan ekspor dihapus."
else
    echo "  Data tetap ada di ~/.local/share/hydrabreak (hapus dengan: ./uninstall.sh --purge)"
fi
