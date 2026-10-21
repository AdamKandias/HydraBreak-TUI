# shellcheck shell=bash
# HydraBreak — teks pengingat (notifikasi per-OS ada di platform.sh).

# Pilih satu tips acak dari argumen
hb_pick() { local n=$#; (( n > 0 )) || return; local i=$(( RANDOM % n + 1 )); printf '%s' "${!i}"; }

# Judul & isi pengingat. Output: "judul<SEP>isi"
hb_reminder_message() {
    local r=$1 extra=${2:-} t b
    case $r in
        eye)
            t="👁 Istirahatkan mata (20-20-20)"
            b="Alihkan pandangan ke objek sejauh ±6 meter selama ${EYE_DURATION_SEC} detik. Jangan lupa berkedip." ;;
        water)
            t="💧 Waktunya minum"
            b=$(hb_pick "Minum segelas air (±${WATER_DEFAULT_ML} ml), lalu catat." \
                        "Fokus boleh, dehidrasi jangan. Ambil beberapa teguk air." \
                        "Botolmu masih penuh? Saatnya minum sebentar.") ;;
        move)
            t="🚶 Berdiri & bergerak"
            b=$(hb_pick "Berdiri dan berjalan ringan ${MOVE_DURATION_MIN} menit — ke dapur, isi botol, atau naik-turun tangga." \
                        "Sudah ${MOVE_INTERVAL_MIN} menit duduk. Berdiri, rentangkan badan, jalan sebentar." \
                        "Active microbreak: ${MOVE_DURATION_MIN} menit aktivitas ringan.") ;;
        stretch)
            t="🤸 Peregangan"
            b=$(hb_pick "Putar bahu ke belakang 10x, lalu tarik dagu ke belakang perlahan (chin tuck)." \
                        "Regangkan pergelangan tangan: luruskan lengan, tarik jari ke belakang 15 detik tiap sisi." \
                        "Miringkan kepala ke kanan & kiri perlahan, tahan 15 detik. Jangan dipaksa." \
                        "Berdiri, tangan di pinggang, condongkan badan sedikit ke belakang untuk punggung.") ;;
        posture)
            t="🪑 Cek postur"
            b="Punggung tersangga, bahu rileks, pergelangan netral, kaki menapak, atas layar ≈ setinggi mata." ;;
        longwork)
            t="⏳ Sudah lama tanpa jeda"
            b="Kamu sudah bekerja ${extra:-lama} tanpa jeda gerak. Ambil istirahat beberapa menit." ;;
        focus_done)
            t="🎯 Sesi fokus selesai"
            b="Kerja bagus! Ambil jeda ${FOCUS_BREAK_MIN} menit: berdiri, minum, lihat jauh." ;;
        vision_too_close)
            t="📷 Terlalu dekat dengan layar"
            b="Jarak wajah ke layar sekitar ${extra:-?} cm. Mundur sedikit — idealnya ±50–70 cm (sepanjang lengan)." ;;
        vision_posture)
            t="📷 Postur mulai berubah"
            b="Kamera mendeteksi ${extra:-badan membungkuk}. Tegakkan punggung, rilekskan bahu, dan sejajarkan kepala." ;;
        vision_blink)
            t="📷 Jarang berkedip"
            b="Kedipan sekitar ${extra:-?}x/menit (normal ±15). Kedipkan mata perlahan 10 kali, lalu lihat jauh sebentar." ;;
        *) t="HydraBreak"; b="$extra" ;;
    esac
    printf '%s%s%s' "$t" "$HB_SEP" "$b"
}

