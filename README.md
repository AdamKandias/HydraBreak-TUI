# 💧 HydraBreak

**Drink. Move. Rest. Repeat.**

HydraBreak adalah aplikasi **personal wellness reminder & habit tracker** berbasis **Bash** untuk Ubuntu/Linux. Aplikasi ini ditujukan bagi orang yang lama bekerja di depan komputer, seperti programmer, mahasiswa, dan pekerja kantoran.

Namanya memang berawal dari *hydration break*, tetapi cakupannya lebih luas. HydraBreak mengingatkan kamu untuk minum, mengistirahatkan mata (20-20-20), berdiri dan bergerak, melakukan peregangan, mengecek postur, dan mengambil jeda setelah fokus panjang. Aplikasi juga menghitung berapa lama kamu sudah bekerja. Semua aktivitas dicatat di SQLite lokal, dirangkum menjadi laporan harian, mingguan, dan bulanan, dikirim otomatis ke **Telegram**, dan bisa diekspor ke **Excel (.xlsx), JSON, dan Markdown**.

> ⚠️ HydraBreak adalah alat bantu kebiasaan, **bukan alat medis**. Interval default adalah pilihan desain aplikasi yang bisa diubah, bukan angka medis universal. Persentase di laporan adalah indikator penyelesaian pengingat, bukan skor kesehatan.

---

## ✨ Fitur

| Modul | Yang dilakukan |
|---|---|
| 🖥️ **TUI interaktif** | Dashboard real-time di terminal (bash murni + ANSI, tanpa `dialog`/`whiptail`): durasi sesi, waktu sejak jeda terakhir, progres air, hitung mundur tiap pengingat, dan menu satu tombol. |
| 👁️ **Eye care 20-20-20** | Pengingat tiap 20 menit dan layar terpandu dengan hitung mundur 20 detik untuk melihat objek sejauh ±6 m. |
| 💧 **Hidrasi** | Pengingat minum, pencatatan cepat 150/250/350/500 ml, serta target harian yang bisa diubah atau dimatikan. |
| 🚶 **Movement** | Pengingat berdiri/berjalan (*active microbreak*, default 3 menit tiap 30 menit) dengan timer terpandu. |
| 🤸 **Peregangan** | Rutinitas terpandu 6 gerakan (leher, chin tuck, bahu, pergelangan, punggung atas, badan samping) dengan durasi 20 detik per gerakan. |
| 🪑 **Postur & ergonomi** | Checklist 5 poin berdasarkan panduan OSHA. Saran perbaikan muncul untuk poin yang belum terpenuhi. |
| ⏱️ **Work awareness** | Tiga metrik terpisah: *session time*, *active time estimate* (dari durasi idle desktop), dan *uninterrupted time* (waktu sejak jeda terakhir), ditambah peringatan bila bekerja terlalu lama tanpa jeda. |
| 🤖 **Sesi kerja otomatis** | Sesi dimulai saat ada aktivitas keyboard/mouse dan diakhiri setelah idle 20 menit. Idle ≥ 5 menit dicatat sebagai *jeda alami* dan mereset timer mata, gerak, dan postur. |
| 🎯 **Fokus & mindful break** | Sesi fokus (25/50/90 menit atau durasi lain), jeda napas perlahan 1 menit, catatan energi 1–5, dan mode *Jangan Ganggu* untuk rapat atau presentasi. |
| 🔔 **Notifikasi pintar** | `notify-send` dengan tombol **Selesai / Tunda / Lewati** (bila didukung libnotify), jam tenang, snooze, dan pengingat yang otomatis diam saat kamu sedang idle. |
| 📨 **Telegram** | Laporan harian, mingguan, dan bulanan otomatis beserta lampiran ekspor. Bot interaktif (`/today`, `/week`, `/water 250`, `/done eye`, `/export`, …), pengingat dengan tombol inline, dan hanya chat ID yang diizinkan yang dilayani. |
| 📊 **Laporan** | Harian, kemarin, 7 hari, bulanan, atau rentang tanggal: ringkasan per hari, hari paling konsisten, dan pengingat yang paling sering dilewati. |
| 📦 **Ekspor** | **Excel (.xlsx)** rapi berisi 4 sheet (Ringkasan, Per Hari, Aktivitas, Sesi Kerja) dengan header berwarna, filter, format jam/tanggal/persen, dan baris TOTAL berformula. Tersedia juga JSON terstruktur dan Markdown siap baca, untuk periode harian, mingguan, bulanan, atau rentang tanggal. |
| 🗄️ **SQLite lokal** | Desain *event log* dengan mode WAL, tetap berfungsi offline, dan data tidak keluar dari komputer kecuali kamu mengaktifkan Telegram. |
| ⚙️ **systemd --user** | Daemon pengingat dan bot Telegram berjalan sebagai dua service terpisah, jadi pengingat tetap jalan walau Telegram sedang bermasalah. |

---

## 🔬 Dasar ilmiah

Setiap pengingat punya alasan dan sumber. Isi lengkapnya bisa dibuka dari TUI (tombol `i`) atau di [share/science.txt](share/science.txt).

| Fitur | Dasar | Catatan kejujuran ilmiah |
|---|---|---|
| **Jeda mata 20-20-20** | Penggunaan layar lama berkaitan dengan *digital eye strain* (mata kering, pandangan kabur, sakit kepala). Melihat jauh memberi jeda dari fokus dekat. | Studi *"20-20-20 Rule: Are These Numbers Justified?"* (2023, n=30) tidak menemukan perbedaan signifikan antar jadwal jeda. Aturan ini dipakai sebagai pengingat praktis, bukan terapi yang terbukti kuat. |
| **Hidrasi** | Asupan air total mencakup minuman dan air dari makanan, dan kebutuhannya berbeda per individu (IOM, 2005). | Target dan interval bisa diubah atau dimatikan. Orang dengan kondisi medis tertentu mungkin perlu membatasi cairan. |
| **Gerak** | WHO (2020) menganjurkan membatasi perilaku sedentari dan menggantinya dengan aktivitas fisik intensitas apa pun. Tinjauan sistematis *active microbreaks* (2022) menyebut jeda ringan ±2–3 menit tiap ±30 menit berpotensi bermanfaat. | Tidak ada satu jadwal yang cocok untuk semua orang. |
| **Peregangan & jeda kerja** | Peregangan mengurangi postur statis berkepanjangan. | Cochrane (2025): bukti efek jadwal istirahat terhadap nyeri dan produktivitas masih belum pasti. |
| **Postur** | Panduan OSHA: monitor di depan, bagian atas layar setinggi atau di bawah mata, postur netral. | HydraBreak **tidak** mendeteksi postur (tanpa kamera/sensor). Fiturnya berupa checklist. |
| **Durasi kerja** | Menampilkan waktu sesi, estimasi waktu aktif, dan waktu tanpa jeda secara terpisah. | Waktu sesi ≠ waktu produktif. HydraBreak hanya membaca **durasi idle**, tidak pernah membaca isi ketikan. |

**Referensi**
1. *20-20-20 Rule: Are These Numbers Justified?* Optometry and Vision Science, 2023.
2. *Digital Eye Strain — A Comprehensive Review*, 2022.
3. WHO, *Guidelines on Physical Activity and Sedentary Behaviour*, 2020.
4. *Effects of Active Microbreaks on the Physical and Mental Well-being of Office Workers: A Systematic Review*, 2022.
5. *Work-break interventions for preventing musculoskeletal symptoms and disorders in healthy workers*, Cochrane Database of Systematic Reviews, 2025.
6. Institute of Medicine, *Dietary Reference Intakes for Water, Potassium, Sodium, Chloride, and Sulfate*, 2005.
7. OSHA, *Computer Workstations eTool — Monitors; Work Process*.

---

## 🏗️ Arsitektur

```
                ┌──────────────────────────┐
   kamu  ─────▶ │  TUI  /  CLI (hydrabreak)│ ── catat, laporan, ekspor, pengaturan
                └────────────┬─────────────┘
                             │
 ┌───────────────────────┐   ▼   ┌────────────────────────┐
 │ hydrabreak-daemon     │◀────▶ │   SQLite (event log)   │ ◀────▶ ┌──────────────────────┐
 │ • cek pengingat 30 dtk│       │ events · work_sessions │        │ hydrabreak-telegram  │
 │ • deteksi idle        │       │ reminder_state         │        │ • long polling bot   │
 │ • sesi kerja otomatis │       │ app_state · views      │        │ • /today /week …     │
 │ • laporan terjadwal   │       └───────────┬────────────┘        │ • tombol inline      │
 └─────┬─────────────────┘                   │                     └──────────┬───────────┘
       │ notify-send (Selesai/Tunda/Lewati)  ▼                                │
       ▼                         Export engine: XLSX · JSON · MD             ▼
   Desktop GNOME                                                     Telegram Bot API
```

- **Daemon** dan **bot** adalah dua proses terpisah, jadi gangguan jaringan Telegram tidak menghentikan pengingat.
- TUI hanya menampilkan dan mencatat. Menutup TUI tidak mematikan pengingat.
- Semua tanggal dihitung lewat SQLite, sehingga perilakunya sama di GNU `date` maupun BSD `date`.

---

## 📥 Instalasi (Ubuntu)

```bash
sudo apt update
sudo apt install -y bash python3 curl jq zip libnotify-bin

cd HydraBreak
chmod +x install.sh
./install.sh            # tambahkan -y untuk tanpa tanya, --service untuk langsung aktifkan daemon
```

Installer akan:
1. memasang dependensi yang belum ada (dengan konfirmasi),
2. membuat symlink `~/.local/bin/hydrabreak`,
3. membuat config `~/.config/hydrabreak/config` (chmod 600) dan database,
4. membuat launcher **HydraBreak** di menu aplikasi GNOME,
5. menawarkan untuk mengaktifkan daemon lewat `systemd --user`.

Cek lingkungan kapan saja:

```bash
hydrabreak doctor
```

**Kebutuhan:** Ubuntu 22.04+ (atau distro dengan systemd), bash ≥ 3.2, `sqlite3` CLI **atau** Python 3 dengan modul SQLite bawaan, `curl`, `jq`, `zip` (untuk membuat .xlsx; Python 3 menjadi cadangan), dan `libnotify-bin`. Installer otomatis memakai backend Python bila `sqlite3` CLI tidak tersedia, sehingga tidak perlu akses root hanya untuk database. Tombol aksi di notifikasi butuh libnotify ≥ 0.7.10 (Ubuntu 24.04 sudah memilikinya). Deteksi idle memakai GNOME Mutter IdleMonitor (X11 & Wayland) atau `xprintidle` (X11).

---

## 🚀 Cara pakai

### TUI

```bash
hydrabreak          # atau: hydrabreak tui
```

```
  💧 HydraBreak · Hai, Adam   Senin, 19 Oktober 2026 · 14:32:10
  Drink. Move. Rest. Repeat.
 ──────────────────────────────────────────────────────────────────
  SESI KERJA
   ● Berjalan sejak 09:12 · durasi 05:20:11 · aktif ±4j 50m
   Sejak jeda terakhir 38m  ████████░░░░░░░░░░░░ batas 90m
   🎯 Fokus  sisa 23:10 dari 50m  ██████████░░░░░░░░░░

  HARI INI  kerja 5j 20m · konsistensi 72%
   Air          ████████████░░░░░░░░ 1250/2000 ml · 5x   berikutnya 12:40
   Mata         9/12 (75%)                     berikutnya 04:12
   Gerak        4/5 (80%)                      ● SAATNYA
   Peregangan   1/2 (50%)                      berikutnya 38:00
   Postur       2/3 (66%)                      berikutnya 21:05
 ──────────────────────────────────────────────────────────────────
  ● daemon aktif  ● Telegram
 ──────────────────────────────────────────────────────────────────
  [w] Minum  [e] Mata  [m] Gerak  [s] Regang  [p] Postur  [b] Napas
  [k] Kerja  [f] Fokus  [n] Energi  [d] Jangan ganggu  [z] Tunda/lewati
  [r] Laporan  [x] Ekspor  [t] Telegram  [c] Pengaturan  [i] Sains  [?] Bantuan  [q] Keluar
```
*(tampilan ilustrasi)*

| Tombol | Aksi | Tombol | Aksi |
|---|---|---|---|
| `w` | Catat minum | `k` | Mulai / akhiri sesi kerja |
| `e` | Jeda mata terpandu (20 dtk) | `f` | Mulai / hentikan sesi fokus |
| `m` | Jeda gerak dengan timer | `n` | Catat energi 1–5 |
| `s` | Peregangan terpandu | `d` | Jangan ganggu 30/60/120 menit |
| `p` | Checklist postur | `z` | Tunda / lewati pengingat |
| `b` | Napas perlahan 1 menit | `D` | Jalankan daemon di latar belakang |
| `r` | Laporan | `x` | Ekspor |
| `t` | Menu Telegram | `c` | Pengaturan (↑/↓, Enter, Spasi) |
| `i` | Dasar ilmiah | `q` | Keluar |

### CLI

```bash
hydrabreak status                         # ringkasan + pengingat berikutnya

hydrabreak log water 250 "setelah makan"  # catat minum
hydrabreak done eye                       # eye | move | stretch | posture | break
hydrabreak skip posture
hydrabreak snooze move 10
hydrabreak mood 4 "segar"

hydrabreak work start | stop | status
hydrabreak focus start 50 | stop | status
hydrabreak dnd 60 | off

hydrabreak report daily [2026-10-19]
hydrabreak report weekly
hydrabreak report monthly [2026-09]
hydrabreak report range 2026-10-01 2026-10-19

hydrabreak export daily all                       # xlsx + json + md
hydrabreak export weekly xlsx
hydrabreak export monthly 2026-09 xlsx,md
hydrabreak export range 2026-10-01 2026-10-19 xlsx

hydrabreak config show | edit | get KEY | set KEY VALUE
hydrabreak help
```

---

## 📨 Telegram

1. Buat bot lewat **@BotFather** (`/newbot`) dan salin token-nya.
2. Jalankan panduan interaktif:
   ```bash
   hydrabreak telegram setup
   ```
   Panduan ini meminta token, mendeteksi chat ID setelah kamu mengirim `/start` ke bot, lalu mengirim pesan uji. Langkah yang sama juga tersedia di TUI → `t`.
3. Aktifkan service bot dan laporan otomatis:
   ```bash
   hydrabreak install-service
   ```

| Perintah bot | Fungsi |
|---|---|
| `/today` · `/week` · `/month` | Laporan hari ini / 7 hari / bulan ini |
| `/stats` | Status sesi & pengingat berikutnya |
| `/water 250` | Catat minum |
| `/done eye\|move\|stretch\|posture\|break` | Catat jeda |
| `/skip <jenis>` | Lewati pengingat |
| `/work start\|stop` | Sesi kerja |
| `/focus 50` · `/focus stop` | Sesi fokus |
| `/mood 4 catatan` | Catat energi |
| `/dnd 60` · `/dnd off` | Jangan ganggu |
| `/export day\|week\|month` | Kirim file Excel + JSON + Markdown |
| `/help` | Bantuan |

**Laporan otomatis** (atur lewat config atau TUI → `c`):

```bash
REPORT_TIME="21:00"          # laporan harian
WEEKLY_REPORT_DAY="7"        # 1=Senin … 7=Minggu
WEEKLY_REPORT_TIME="21:05"
MONTHLY_REPORT_TIME="21:10"  # dikirim tanggal 1 untuk bulan sebelumnya
REPORT_ATTACH_EXPORT="1"     # lampirkan Excel/JSON/MD
TELEGRAM_REMINDERS="0"       # 1 = pengingat juga dikirim ke Telegram, lengkap dengan tombol
```

Contoh pesan laporan harian:

```
💧 HydraBreak — Laporan Harian
Senin, 19 Oktober 2026

⏱ Sesi kerja     : 7j 20m (aktif ±6j 10m) · 2 sesi
💧 Air           : 1500 / 2000 ml (75%) · 6 kali
👁 Jeda mata     : 12/15 (80%)
🚶 Gerak         : 6/8 (75%)
🤸 Peregangan    : 3/4 (75%)
🪑 Cek postur    : 4/5 (80%)
🧘 Jeda mindful  : 2 kali · jeda alami (idle) 3 kali
🎯 Sesi fokus    : 5 selesai, 0 dihentikan · 4j 10m
⏭ Ditunda/lewat : 3 ditunda · 5 dilewati
📈 Konsistensi kebiasaan: 77%
```
*(data ilustrasi)*

**Keamanan:** bot hanya melayani ID di `TELEGRAM_CHAT_ID` (boleh lebih dari satu, dipisah koma). Token dikirim ke `curl` lewat stdin (`-K -`) sehingga tidak muncul di `ps`, dan file config di-`chmod 600`.

---

## 📦 Format ekspor

File tersimpan di `~/.local/share/hydrabreak/exports/` (bisa diubah lewat `EXPORT_DIR`).

| File | Isi | Cocok untuk |
|---|---|---|
| `hydrabreak_<periode>_<tgl>.xlsx` | Workbook Excel 4 sheet (lihat di bawah) | Excel, LibreOffice Calc, Google Sheets |
| `hydrabreak_<periode>_<tgl>.json` | `{ range, totals, daily_summary[], work_sessions[], events[] }` | Python / API |
| `hydrabreak_<periode>_<tgl>.md` | Laporan siap baca dengan tabel | Arsip, catatan, GitHub |

**Isi file Excel:**

| Sheet | Isi |
|---|---|
| **Ringkasan** | Judul & periode, metrik utama (sesi kerja, waktu aktif, air vs target, fokus, jeda, energi, konsistensi), serta tabel penyelesaian per aktivitas dengan baris TOTAL |
| **Per Hari** | Satu baris per tanggal (23 kolom): jam kerja, air, mata/gerak/peregangan/postur (selesai vs pengingat, %), fokus, jeda, energi, ditambah baris **TOTAL** berformula (`SUM`, rasio, rata-rata) |
| **Aktivitas** | Log aktivitas berlabel bahasa Indonesia (waktu, aktivitas, status, ml, durasi, energi, sumber, catatan) |
| **Sesi Kerja** | Mulai, selesai, durasi, waktu aktif, status, dan sumber setiap sesi |

Semua sheet tabel memakai header berwarna yang dibekukan, *auto-filter*, lebar kolom yang pas, dan format sel yang benar (tanggal `dd/mm/yyyy`, durasi `[h]:mm`, persen, ribuan). Jadi data bisa langsung diurutkan, difilter, atau dibuat grafik. File dibuat langsung oleh Bash + SQLite + `zip` tanpa Python atau LibreOffice. `csv` masih diterima sebagai alias dan otomatis dialihkan ke `xlsx`.

Contoh analisis dengan Python:

```python
import pandas as pd
df = pd.read_excel("hydrabreak_weekly_2026-10-13_2026-10-19.xlsx", sheet_name="Per Hari")
print(df[["Tanggal", "Sesi kerja", "Air (ml)", "Mata %"]])
```

---

## 🗄️ Database

Lokasi: `~/.local/share/hydrabreak/hydrabreak.sqlite3`. Skema lengkap ada di [db/schema.sql](db/schema.sql).

| Tabel / View | Kegunaan |
|---|---|
| `events` | Event log: `event_type` (water, eye, move, stretch, posture, break, focus, mood, idle_break, longwork), `status` (completed, skipped, snoozed, notified, interrupted), `amount_ml`, `duration_sec`, `value`, `source` (cli, tui, telegram, notify, daemon, auto), `note`, `created_at` |
| `work_sessions` | Sesi kerja: `started_at`, `ended_at`, `active_sec` |
| `reminder_state` | Per pengingat: `last_notified_at`, `last_done_at`, `snooze_until` (epoch) |
| `app_state` | Key-value: offset Telegram, laporan terkirim, sesi fokus, heartbeat daemon, DND |
| `v_event_daily`, `v_work_daily` | View ringkasan per hari, dipakai oleh laporan & ekspor |

Karena desainnya *event log*, laporan untuk rentang apa pun cukup dihitung dengan query tanpa tabel tambahan. Contoh:

```sql
SELECT day, water_ml, eye_done, eye_reminders FROM v_event_daily ORDER BY day DESC LIMIT 7;
```

---

## ⚙️ Konfigurasi

File `~/.config/hydrabreak/config` bisa diedit lewat TUI (`c`), `hydrabreak config set KEY VALUE`, atau `hydrabreak config edit`. Daemon membaca ulang config setiap tick, jadi perubahan langsung berlaku tanpa restart. Daftar lengkapnya ada di [config/config.example](config/config.example).

| Kunci | Default | Keterangan |
|---|---|---|
| `EYE_INTERVAL_MIN` / `EYE_DURATION_SEC` | 20 / 20 | Aturan 20-20-20 |
| `WATER_INTERVAL_MIN` / `WATER_DEFAULT_ML` / `WATER_DAILY_GOAL_ML` | 45 / 250 / 2000 | Isi target 0 untuk tanpa target |
| `MOVE_INTERVAL_MIN` / `MOVE_DURATION_MIN` | 30 / 3 | Active microbreak |
| `STRETCH_INTERVAL_MIN` | 60 | |
| `POSTURE_INTERVAL_MIN` | 45 | |
| `LONGWORK_WARN_MIN` | 90 | Peringatan kerja tanpa jeda |
| `FOCUS_DURATION_MIN` / `FOCUS_BREAK_MIN` | 50 / 10 | |
| `ONLY_DURING_WORK` | 1 | Pengingat hanya saat sesi kerja aktif |
| `QUIET_HOURS_START` / `_END` | 22:00 / 07:00 | Tanpa notifikasi |
| `IDLE_THRESHOLD_MIN` / `IDLE_BREAK_MIN` | 3 / 5 | Batas idle / batas jeda alami |
| `AUTO_WORK_SESSION` / `AUTO_STOP_IDLE_MIN` | 1 / 20 | Sesi kerja otomatis |
| `*_ENABLED` | 1 | Nyalakan/matikan tiap modul |

---

## 🧩 Layanan systemd

```bash
hydrabreak install-service       # pasang & aktifkan
hydrabreak service-status
journalctl --user -u hydrabreak-daemon -f
journalctl --user -u hydrabreak-telegram -f
hydrabreak uninstall-service
```

Tanpa systemd, jalankan langsung dengan `hydrabreak daemon` dan `hydrabreak bot`, atau tekan `D` di TUI.

---

## 🧪 Pengujian & demo

```bash
./tests/smoke.sh            # 39 uji end-to-end di direktori sementara
hydrabreak demo seed 14     # isi 14 hari data contoh (source=demo) untuk presentasi
hydrabreak demo clear       # hapus data demo
```

`smoke.sh` menguji pencatatan, validasi input, keamanan kutip SQL, jatuh tempo pengingat, penyelesaian fokus, deteksi jeda alami, auto-stop sesi, seluruh laporan, dan semua format ekspor. Untuk eksperimen tanpa menyentuh data asli, set `HYDRABREAK_HOME=/tmp/coba` sehingga config dan data dipisah ke folder itu.

---

## 📁 Struktur proyek

```
HydraBreak/
├── bin/hydrabreak               # entry point CLI + dispatcher perintah
├── lib/
│   ├── core.sh                  # path, config, util waktu/format, akses SQLite
│   ├── activity.sh              # pencatatan event, sesi kerja, fokus, state pengingat
│   ├── reports.sh               # ringkasan & laporan teks
│   ├── exporter.sh              # ekspor JSON / Markdown + dispatcher format
│   ├── xlsx.sh                  # pembuat workbook Excel (.xlsx) murni Bash + SQLite
│   ├── notify.sh                # notifikasi desktop, teks pengingat, deteksi idle
│   ├── telegram.sh              # Bot API, perintah bot, laporan Telegram
│   ├── daemon.sh                # loop pengingat, auto-session, laporan terjadwal
│   └── tui.sh                   # dashboard & layar terpandu
├── db/schema.sql                # skema SQLite + view ringkasan
├── config/config.example        # konfigurasi default (berkomentar)
├── systemd/                     # unit hydrabreak-daemon & hydrabreak-telegram
├── share/
│   ├── science.txt              # dasar ilmiah (tampil di TUI)
│   └── hydrabreak.desktop       # launcher menu aplikasi
├── tests/smoke.sh               # uji end-to-end
├── install.sh / uninstall.sh
└── README.md
```

---

## 🔒 Privasi

- Semua data disimpan **lokal** di SQLite.
- Deteksi aktivitas hanya membaca **durasi idle** dari desktop (GNOME/X11). Tidak ada keylogging, screenshot, maupun pembacaan isi ketikan. Fitur ini bisa dimatikan dengan `IDLE_DETECTION="0"`.
- Data hanya dikirim ke Telegram bila kamu mengaktifkannya sendiri.

## ⚠️ Keterbatasan

- Postur tidak dideteksi otomatis, hanya berupa checklist.
- Estimasi waktu aktif bergantung pada deteksi idle. Tanpa GNOME/xprintidle, seluruh waktu sesi dianggap aktif.
- Sesi yang melewati tengah malam dihitung pada tanggal mulainya.
- Tombol aksi di notifikasi butuh libnotify ≥ 0.7.10. Di versi lama, notifikasi tetap muncul tanpa tombol, dan pencatatan bisa dilakukan lewat TUI, CLI, atau Telegram.

---

*HydraBreak — proyek Praktikum Sistem Operasi. Bash · SQLite · systemd · Telegram Bot API.*
