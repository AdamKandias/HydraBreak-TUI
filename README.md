# 💧 HydraBreak

**Drink. Move. Rest. Repeat.**

HydraBreak adalah aplikasi **personal wellness reminder & habit tracker** berbasis **Bash** dengan antarmuka **TUI**. Aplikasi ini berjalan di **Linux, macOS, dan Windows** dan ditujukan bagi orang yang lama bekerja di depan komputer, seperti programmer, mahasiswa, dan pekerja kantoran.

Namanya berawal dari *hydration break*, tetapi cakupannya jauh lebih luas:

- **Pengingat sehat**: minum air, jeda mata 20-20-20, berdiri/bergerak, peregangan, cek postur, dan jeda setelah fokus panjang.
- **Kesadaran kerja**: berapa lama kamu sudah bekerja dan sudah berapa lama tanpa jeda.
- **Log aplikasi**: aplikasi apa yang kamu pakai, berapa lama (misalnya VS Code 3 jam 12 menit), dan berapa kali dibuka/ditutup.
- **Kamera (opsional)**: deteksi postur membungkuk, jarak wajah ke layar, jarang berkedip, dan kehadiran di depan layar, semuanya diproses lokal.
- **Laporan**: harian, mingguan, dan bulanan, dikirim otomatis ke **Telegram**, dan bisa diekspor ke **Excel (.xlsx), JSON, dan Markdown**.

> ⚠️ HydraBreak adalah alat bantu kebiasaan, **bukan alat medis**. Interval default adalah pilihan desain aplikasi yang bisa diubah, bukan angka medis universal. Persentase dan deteksi kamera adalah perkiraan/indikator kebiasaan, bukan penilaian kesehatan.

---

## ✨ Fitur

| Modul | Yang dilakukan |
|---|---|
| 🖥️ **TUI interaktif** | Dashboard real-time di terminal (bash murni + ANSI, tanpa `dialog`/`whiptail`). Isinya: durasi sesi, waktu sejak jeda terakhir, progres air, hitung mundur tiap pengingat, aplikasi aktif, status kamera, dan menu satu tombol. Tampilan menyesuaikan ukuran terminal. |
| 👁️ **Eye care 20-20-20** | Pengingat tiap 20 menit dan layar terpandu dengan hitung mundur 20 detik untuk melihat objek sejauh ±6 m. Dengan kamera, jeda mata tercatat **otomatis** saat kamu berpaling dari layar. |
| 💧 **Hidrasi** | Pengingat minum, pencatatan cepat 150/250/350/500 ml, serta target harian yang bisa diubah atau dimatikan. |
| 🚶 **Movement** | Pengingat berdiri/berjalan (*active microbreak*, default 3 menit tiap 30 menit) dengan timer terpandu. |
| 🤸 **Peregangan** | Rutinitas terpandu 6 gerakan (leher, chin tuck, bahu, pergelangan, punggung atas, badan samping). |
| 🪑 **Postur & ergonomi** | Checklist 5 poin berdasarkan panduan OSHA. Dengan kamera, HydraBreak **mendeteksi** kepala turun/membungkuk, badan condong ke layar, bahu atau kepala miring, lalu memberi peringatan. |
| ⏱️ **Work awareness** | Tiga metrik terpisah: *session time*, *active time estimate*, dan *uninterrupted time*, ditambah peringatan bila bekerja terlalu lama tanpa jeda. |
| 🤖 **Sesi kerja otomatis** | Sesi dimulai saat ada aktivitas keyboard/mouse dan berakhir setelah idle 20 menit. Idle ≥ 5 menit dicatat sebagai *jeda alami*. |
| 💻 **Log aplikasi** | Mencatat aplikasi di depan layar tiap 5 detik: total waktu per aplikasi, berapa kali menjadi jendela aktif, berapa kali **dibuka/ditutup**, dan linimasa harian. Waktu hanya dihitung saat kamu aktif. |
| 📷 **Kamera (opsional)** | Python + MediaPipe/OpenCV, berjalan offline. Mendeteksi postur, jarak ke layar (dari ukuran iris), laju kedipan, menoleh dari layar, dan kehadiran. Kamera otomatis dijeda saat Zoom/Teams/dll. terbuka. |
| 🎯 **Fokus & mindful break** | Sesi fokus (25/50/90 menit), jeda napas perlahan 1 menit, catatan energi 1–5, dan mode *Jangan Ganggu*. |
| 🔔 **Notifikasi** | Linux `notify-send` (dengan tombol **Selesai / Tunda / Lewati**), macOS Notification Center (tombol via `alerter`), dan Windows Toast. Ada jam tenang, snooze, dan pengingat diam saat idle. |
| 📨 **Telegram** | Laporan otomatis beserta lampiran ekspor, bot interaktif (`/today`, `/apps`, `/cam`, `/water 250`, `/export`, …), dan pengingat dengan tombol inline. |
| 📦 **Ekspor** | **Excel (.xlsx)** hingga 7 sheet dengan header berwarna, filter, dan baris TOTAL berformula, ditambah JSON dan Markdown. |
| 🖧 **Lintas platform** | Ubuntu/Linux (systemd), macOS (launchd), dan Windows 10/11 (Git Bash atau WSL; layanan via folder Startup). |

---

## 🔬 Dasar ilmiah

Setiap pengingat punya alasan dan sumber. Isi lengkapnya bisa dibuka dari TUI (tombol `i`) atau di [share/science.txt](share/science.txt).

| Fitur | Dasar | Catatan kejujuran ilmiah |
|---|---|---|
| **Jeda mata 20-20-20** | Penggunaan layar lama berkaitan dengan *digital eye strain*. Melihat jauh memberi jeda dari fokus dekat. | Studi *"20-20-20 Rule: Are These Numbers Justified?"* (2023, n=30) tidak menemukan perbedaan signifikan antar jadwal jeda. Jadi aturan ini dipakai sebagai pengingat praktis. |
| **Kedipan** | Saat menatap layar, laju kedipan turun drastis (Patel dkk., 1991). Kedipan dideteksi dengan *Eye Aspect Ratio* (Soukupová & Čech, 2016). | Pada 8 fps, sebagian kedipan sangat cepat bisa terlewat. Angkanya perkiraan. |
| **Jarak ke layar** | Diameter iris manusia relatif konstan (±11,7 mm), jadi jarak bisa diestimasi dari ukuran iris di gambar (MediaPipe Iris, Ablavatski dkk., 2020). | Akurasi ±10–20% tergantung kamera; bisa dikoreksi saat kalibrasi (`--distance`). |
| **Hidrasi** | Asupan air total mencakup minuman dan air dari makanan, dan kebutuhannya berbeda per individu (IOM, 2005). | Target bisa diubah atau dimatikan. |
| **Gerak** | WHO (2020): batasi perilaku sedentari. Tinjauan *active microbreaks* (2022): jeda ringan ±2–3 menit tiap ±30 menit berpotensi bermanfaat. | Tidak ada satu jadwal yang cocok untuk semua orang. |
| **Peregangan & jeda kerja** | Peregangan mengurangi postur statis berkepanjangan. | Cochrane (2025): bukti efek jadwal istirahat terhadap nyeri dan produktivitas masih belum pasti. |
| **Postur** | Panduan OSHA: monitor di depan, bagian atas layar setinggi/di bawah mata, postur netral. Deteksi pose memakai BlazePose (Bazarevsky dkk., 2020). | Kamera laptop hanya melihat dari depan, jadi postur dinilai **relatif terhadap kalibrasi pribadi**, bukan diukur dari samping. |
| **Durasi kerja** | Waktu sesi, estimasi waktu aktif, dan waktu tanpa jeda ditampilkan terpisah. | Waktu sesi ≠ waktu produktif. |

**Referensi:** (1) *20-20-20 Rule: Are These Numbers Justified?* Optom Vis Sci 2023 · (2) *Digital Eye Strain — A Comprehensive Review* 2022 · (3) WHO *Guidelines on Physical Activity and Sedentary Behaviour* 2020 · (4) *Effects of Active Microbreaks on Office Workers: A Systematic Review* 2022 · (5) Cochrane, *Work-break interventions for preventing musculoskeletal symptoms* 2025 · (6) IOM, *Dietary Reference Intakes for Water* 2005 · (7) OSHA *Computer Workstations eTool* · (8) Patel dkk., *Effect of visual display unit use on blink rate and tear stability*, Optom Vis Sci 1991 · (9) Soukupová & Čech, *Real-Time Eye Blink Detection using Facial Landmarks*, CVWW 2016 · (10) Ablavatski dkk., *Real-time Pupil Tracking from Monocular Video* (MediaPipe Iris), 2020 · (11) Bazarevsky dkk., *BlazePose*, 2020.

---

## 🏗️ Arsitektur

```
             ┌───────────────────────────┐
  kamu ────▶ │  TUI / CLI (hydrabreak)   │ ── catat, laporan, ekspor, pengaturan
             └─────────────┬─────────────┘
                           ▼
┌────────────────────────┐   ┌──────────────────────────┐   ┌──────────────────────┐
│ hydrabreak-daemon      │◀─▶│     SQLite (event log)   │◀─▶│ hydrabreak-telegram  │
│ • sensor tiap 5 dtk:   │   │ events · work_sessions   │   │ • bot long polling   │
│   idle, app aktif,     │   │ app_usage · app_events   │   │ • /today /apps /cam  │
│   daftar app terbuka   │   │ vision_minutes · state   │   └──────────────────────┘
│ • pengingat tiap 30 dtk│   └─────────────▲────────────┘
│ • laporan terjadwal    │                 │ angka saja (tanpa gambar)
└───┬────────────────────┘   ┌─────────────┴────────────┐
    │ lapisan platform       │ hydrabreak-vision (Py)   │
    ▼                        │ webcam → MediaPipe/OpenCV│
 notify-send / macOS /       │ postur · jarak · kedipan │
 Windows Toast               └──────────────────────────┘
```

- **Lapisan platform** ([lib/platform.sh](lib/platform.sh)) menyatukan perbedaan antar-OS:

  | | Linux | macOS | Windows (Git Bash / WSL) |
  |---|---|---|---|
  | Idle | GNOME Mutter (D-Bus) / `xprintidle` | `ioreg HIDIdleTime` | Win32 `GetLastInputInfo` |
  | Aplikasi aktif & terbuka | GNOME ekstensi *Window Calls* / X11 `xprop`+`wmctrl` / KDE `kdotool` | `lsappinfo` (tanpa izin khusus) | Win32 `GetForegroundWindow` + `Get-Process` |
  | Notifikasi | `notify-send` (+tombol) | Notification Center / `alerter` (+tombol) | Toast (PowerShell) |
  | Layanan | `systemd --user` | `launchd` (LaunchAgents) | folder Startup (VBS, tanpa admin) |

- Di Windows, sensor berjalan sebagai **satu proses PowerShell yang terus hidup** dan mengalirkan satu baris per sampel, jadi tidak ada biaya start PowerShell tiap 5 detik.
- Daemon, bot, dan kamera adalah **proses terpisah**. Gangguan jaringan Telegram atau kamera yang dipakai aplikasi lain tidak menghentikan pengingat.
- Modul kamera hanya menulis **angka** ke SQLite. Daemon Bash yang memutuskan notifikasi (dengan cooldown, jam tenang, dan DND).

---

## 📥 Instalasi

### Ubuntu / Debian

```bash
sudo apt install -y bash sqlite3 curl jq zip libnotify-bin
cd HydraBreak
./install.sh            # -y tanpa tanya · --service aktifkan layanan · --vision pasang modul kamera
```

Untuk log aplikasi di **GNOME Wayland** (default Ubuntu 22.04+), pasang ekstensi [Window Calls](https://extensions.gnome.org/extension/4724/window-calls/). GNOME tidak mengizinkan aplikasi membaca jendela aktif tanpa ekstensi. Di X11, `xprop` sudah cukup (opsional `wmctrl`).

### macOS

```bash
brew install jq                       # sqlite3, curl, zip sudah bawaan
cd HydraBreak && ./install.sh
brew install vjeantet/tap/alerter     # opsional: tombol Selesai/Tunda di notifikasi
```

Launcher `~/Applications/HydraBreak.command` dibuat (klik dua kali untuk membuka Terminal). Layanan dipasang sebagai LaunchAgents dan berjalan otomatis saat login.

### Windows 10/11

**Opsi A — Git Bash** (disarankan):

```bash
# Di PowerShell/CMD:
winget install -e --id Git.Git
winget install -e --id SQLite.SQLite
winget install -e --id jqlang.jq
# Lalu buka "Git Bash":
cd HydraBreak && ./install.sh
```

**Opsi B — WSL (Ubuntu):** ikuti langkah Ubuntu di dalam WSL. Notifikasi, idle, dan log aplikasi tetap membaca **desktop Windows** lewat `powershell.exe`.

Installer memasang perintah `hydrabreak`, launcher di Start Menu, dan layanan di folder Startup (berjalan tanpa jendela dan tanpa hak admin). Pakai **Windows Terminal** untuk tampilan TUI terbaik.

> Repo memakai `.gitattributes` agar skrip `.sh` tetap ber-akhiran baris LF walau di-clone di Windows. Akhiran CRLF akan membuat bash gagal.

### Cek lingkungan

```bash
hydrabreak doctor
```

**Kebutuhan:** bash ≥ 3.2, `sqlite3` CLI (atau Python 3 sebagai backend SQLite), `curl`, `jq`, dan `zip` (cadangan: PowerShell/Python). Untuk kamera dibutuhkan Python 3.9–3.12 (mode penuh MediaPipe; `uv` bisa menyediakannya otomatis) atau Python 3 apa pun (mode lite OpenCV).

---

## 🚀 Cara pakai

### TUI

```bash
hydrabreak          # atau: hydrabreak tui
```

```
    💧 HydraBreak · Hai, Adam   ◆ WELLNESS CONTROL CENTER
  Rabu, 21 Oktober 2026 · 14:32:10  DRINK / MOVE / REST / REPEAT
  ╭─ SESSION ─────────────────────────────────────────────────╮
   ● Berjalan sejak 09:12 · durasi 05:20:11 · aktif ±4j 50m
   Sejak jeda 38m  ████████░░░░░░░░░░░░ batas 90m
  ╰────────────────────────────────────────────────────────────╯
  ╭─ TODAY'S SIGNALS ────────────────────────────────────────╮
  │ HARI INI  kerja 5j 20m · konsistensi 72%
  ├────────────────────────────────────────────────────────────┤
   Air          ████████████░░░░░░░░ 1250/2000 ml · 5x dlm 12:40
   Mata         9/12 (75%)             dlm 04:12
   Gerak        4/5 (80%)              ● SAATNYA
   Peregangan   1/2 (50%)              dlm 38:00
   Postur       2/3 (66%)              dlm 21:05
   Fokus        3 sesi · 2j 30m
   Aplikasi     ▶ Visual Studio Code   Visual Studio Code 3j 12m · Google Chrome 1j 05m
   Kamera       ● 58 cm · 14 kedip/m   postur baik
  ╰────────────────────────────────────────────────────────────╯
   ● REMINDER ON   ● TELEGRAM
  AKSI CEPAT  [w] Minum  [e] Mata  [m] Gerak  [s] Regang  [p] Postur  [b] Napas
  SESI       [k] Kerja  [f] Fokus  [n] Energi  [d] DND  [z] Tunda
  LAINNYA     [a] Aplikasi [v] Kamera [r] Laporan [x] Ekspor [t] Telegram [c] Atur [?] [q]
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
| `a` | **Log aplikasi** (hari ini, 7 hari, bulan, linimasa) | `v` | **Kamera** (aktifkan, kalibrasi, pratinjau, jeda) |
| `r` | Laporan | `x` | Ekspor |
| `t` | Menu Telegram | `c` | Pengaturan (↑/↓, Enter, Spasi) |
| `i` | Dasar ilmiah | `q` | Keluar |

### CLI

```bash
hydrabreak status                         # ringkasan + pengingat berikutnya

hydrabreak log water 250 "setelah makan"  # catat minum
hydrabreak done eye                       # eye | move | stretch | posture | break
hydrabreak skip posture · snooze move 10 · mood 4 "segar"
hydrabreak work start | stop · focus start 50 | stop · dnd 60 | off

hydrabreak apps                           # log aplikasi hari ini
hydrabreak apps weekly | monthly | range 2026-10-01 2026-10-21
hydrabreak apps log [2026-10-21]          # linimasa: kapan pakai apa, kapan buka/tutup

hydrabreak report daily | weekly | monthly [2026-09] | range A B
hydrabreak export daily all               # xlsx + json + md
hydrabreak export weekly xlsx

hydrabreak config show | edit | get KEY | set KEY VALUE
hydrabreak help
```

---

## 💻 Log aplikasi

Daemon mengambil sampel tiap `APP_SAMPLE_SEC` (default 5) detik:

- **Waktu di depan layar**: rentang waktu sebuah aplikasi berada di depan (foreground). Rentang ditutup saat kamu idle ≥ `IDLE_THRESHOLD_MIN` atau layar terkunci, jadi meninggalkan laptop dengan VS Code terbuka tidak ikut terhitung. Jika kamera aktif, membaca tanpa mengetik tetap dihitung karena wajahmu terlihat.
- **Kali fokus**: berapa kali aplikasi menjadi jendela aktif (beralih ke aplikasi itu).
- **Dibuka / ditutup**: perubahan daftar aplikasi berjendela yang terbuka. Aplikasi baru dianggap "ditutup" bila hilang di **dua sampel berturut-turut**, supaya tidak salah hitung karena jendela berkedip.

```
💻 HydraBreak — Log Aplikasi
Rabu, 21 Oktober 2026

Total waktu terlacak: 6j 40m · 9 aplikasi

  APLIKASI                       WAKTU   FOKUS    BUKA   TUTUP  PORSI
  Visual Studio Code            3j 12m     42x      3x      2x  ████░░░░░░ 48%
  Google Chrome                 1j 50m     57x      1x      0x  ██░░░░░░░░ 27%
  Terminal                      0j 45m     30x      2x      2x  █░░░░░░░░░ 11%
```
*(data ilustrasi)*

Nama proses dinormalisasi lintas-OS (`code`/`Code.exe`/"Code" → *Visual Studio Code*, `chrome`/`google-chrome` → *Google Chrome*, dst.). **Privasi:** secara default yang dicatat hanya **nama aplikasi**. Judul jendela (nama file, judul tab) baru dicatat bila `APP_TRACK_TITLES=1`. Aplikasi tertentu bisa dikecualikan lewat `APP_TRACK_EXCLUDE="KeePassXC,1Password"`.

---

## 📷 Kamera (postur, mata, kehadiran)

Modul opsional dalam Python ([vision/hydrabreak_vision.py](vision/hydrabreak_vision.py)). Bash tidak bisa mengolah video, jadi modul ini berjalan sebagai proses terpisah dan hanya menulis angka ke database.

```bash
hydrabreak vision setup              # pasang venv + MediaPipe (±100 MB, sekali saja)
hydrabreak vision calibrate --preview   # duduk tegak 6 detik → acuan postur pribadi
hydrabreak vision preview            # jendela pratinjau dengan angka deteksi (cek posisi kamera)
hydrabreak vision enable             # jalan di latar belakang (otomatis saat login)
hydrabreak vision status | pause 30 | resume | disable
```

| Deteksi | Cara | Hasil |
|---|---|---|
| **Kehadiran** | Wajah ada/tidak di frame | Pergi dari meja = jeda alami. Membaca tanpa mengetik tetap dihitung aktif. |
| **Jarak ke layar** | Ukuran iris (±11,7 mm) → model kamera lubang jarum | Peringatan bila < `VISION_MIN_DISTANCE_CM` (45) selama 30 detik |
| **Kedipan** | *Eye Aspect Ratio* dari titik kelopak mata | Peringatan bila < 8 kedip/menit selama 3 menit |
| **Postur** | Hidung–bahu (BlazePose), kemiringan bahu & kepala, jarak, dibanding kalibrasi | Peringatan bila buruk terus-menerus `VISION_POSTURE_SEC` (60) detik |
| **20-20-20 otomatis** | Kepala menoleh / wajah tidak terlihat ≥ 20 detik | Jeda mata tercatat sendiri (sumber: kamera) |

- **Dua mode**: *mediapipe* (Face Mesh + iris + Pose, akurat, butuh Python 3.9–3.12) dan *lite* (OpenCV Haar cascade: kehadiran, jarak, posisi kepala; semua versi Python). Setup otomatis turun ke lite bila MediaPipe tidak bisa dipasang.
- Bila kamera aktif, pengingat **postur berkala** dimatikan karena postur dipantau langsung. Peringatan kamera punya cooldown 15 menit dan mematuhi jam tenang/DND.
- Kamera **dilepas otomatis** saat aplikasi rapat terbuka (`VISION_PAUSE_APPS`: Zoom, Teams, Webex, FaceTime, OBS, Skype), supaya tidak bentrok di Linux/Windows yang kameranya eksklusif.
- **macOS**: izinkan akses Kamera untuk Terminal (System Settings → Privacy & Security → Camera). Jalankan `vision calibrate` dari Terminal terlebih dulu agar izin diminta.
- Untuk demo tanpa webcam: `hydrabreak vision run --source video.mp4 --force`.

---

## 📨 Telegram

1. Buat bot lewat **@BotFather** (`/newbot`), lalu jalankan `hydrabreak telegram setup`. Langkah yang sama ada di TUI → `t`.
2. `hydrabreak install-service` untuk mengaktifkan bot dan laporan otomatis.

| Perintah bot | Fungsi |
|---|---|
| `/today` · `/week` · `/month` | Laporan hari ini / 7 hari / bulan ini (termasuk aplikasi & kamera) |
| `/stats` | Status sesi & pengingat berikutnya |
| `/apps` · `/apps week` | Log aplikasi |
| `/cam` | Status kamera (hadir, jarak, kedipan, postur) |
| `/water 250` · `/done eye` · `/skip move` | Pencatatan |
| `/work start\|stop` · `/focus 50` · `/mood 4` · `/dnd 60` | Sesi & mode |
| `/export day\|week\|month` | Kirim file Excel + JSON + Markdown |

Laporan otomatis diatur lewat `REPORT_TIME`, `WEEKLY_REPORT_DAY/TIME`, `MONTHLY_REPORT_TIME`, dan `REPORT_ATTACH_EXPORT`. **Keamanan:** bot hanya melayani ID di `TELEGRAM_CHAT_ID`, token dikirim ke `curl` lewat stdin (tidak terlihat di `ps`), dan config di-`chmod 600`.

---

## 📦 Format ekspor

File tersimpan di `~/.local/share/hydrabreak/exports/` (bisa diubah lewat `EXPORT_DIR`).

| Sheet Excel | Isi |
|---|---|
| **Ringkasan** | Metrik utama dan tabel penyelesaian per aktivitas dengan baris TOTAL berformula |
| **Per Hari** | 23 kolom per tanggal (kerja, air, mata/gerak/peregangan/postur, fokus, jeda, energi) + TOTAL |
| **Aktivitas** | Log aktivitas berlabel bahasa Indonesia |
| **Sesi Kerja** | Mulai, selesai, durasi, waktu aktif |
| **Aplikasi** | Per aplikasi: waktu di depan, porsi %, kali fokus, dibuka, ditutup, pertama/terakhir dipakai |
| **Log Aplikasi** | Linimasa fokus + kejadian buka/tutup (+ judul jendela bila diaktifkan) |
| **Kamera** | Per hari: waktu di depan layar, kedipan/menit, jarak rata-rata, % postur kurang baik, peringatan |

Sheet Aplikasi dan Kamera hanya muncul bila ada datanya. Semua sheet memakai header beku, *auto-filter*, dan format sel yang benar (tanggal, durasi `[h]:mm`, persen). **JSON** berisi `daily_summary`, `events`, `work_sessions`, `apps.{summary,usage,open_close}`, dan `vision_daily`. **Markdown** berisi laporan siap baca.

---

## 🗄️ Database

Lokasi: `~/.local/share/hydrabreak/hydrabreak.sqlite3` (skema v2, migrasi otomatis dari v1). Skema lengkap: [db/schema.sql](db/schema.sql).

| Tabel / View | Kegunaan |
|---|---|
| `events` | Event log aktivitas (water, eye, move, …, `vision` untuk peringatan kamera) |
| `work_sessions` | Sesi kerja: mulai, selesai, waktu aktif |
| `reminder_state` | Status tiap pengingat (terakhir dinotifikasi/selesai, snooze) |
| `app_usage` | Rentang fokus aplikasi: `app`, `title`, `started_at`, `ended_at`, `duration_sec` |
| `app_events` | Aplikasi dibuka/ditutup |
| `vision_minutes` | Ringkasan kamera per menit (kehadiran, kedipan, jarak, postur). **Tanpa gambar.** |
| `app_state` | Key-value: Telegram, laporan terkirim, fokus, heartbeat daemon & kamera, DND |
| `v_event_daily`, `v_work_daily`, `v_app_daily`, `v_vision_daily` | View ringkasan per hari |

---

## ⚙️ Konfigurasi

File `~/.config/hydrabreak/config` bisa diedit lewat TUI (`c`), `hydrabreak config set KEY VALUE`, atau `hydrabreak config edit`. Daemon membaca ulang config secara berkala. Daftar lengkap ada di [config/config.example](config/config.example).

| Kunci | Default | Keterangan |
|---|---|---|
| `EYE_INTERVAL_MIN` / `WATER_INTERVAL_MIN` / `MOVE_INTERVAL_MIN` | 20 / 45 / 30 | Interval pengingat |
| `ONLY_DURING_WORK` · `QUIET_HOURS_START/END` | 1 · 22:00/07:00 | Kapan pengingat aktif |
| `IDLE_THRESHOLD_MIN` / `IDLE_BREAK_MIN` / `AUTO_STOP_IDLE_MIN` | 3 / 5 / 20 | Idle, jeda alami, auto-stop sesi |
| `APP_TRACKING` / `APP_SAMPLE_SEC` | 1 / 5 | Log aplikasi |
| `APP_TRACK_TITLES` / `APP_TRACK_EXCLUDE` | 0 / — | Catat judul jendela? Aplikasi yang dikecualikan |
| `VISION_ENABLED` / `VISION_FPS` | 0 / 8 | Kamera aktif? Frame/detik yang dianalisis |
| `VISION_MIN_DISTANCE_CM` / `VISION_POSTURE_SEC` / `VISION_MIN_BLINK_PER_MIN` | 45 / 60 / 8 | Ambang peringatan kamera |
| `VISION_ALERT_COOLDOWN_MIN` / `VISION_PAUSE_APPS` | 15 / Zoom,Teams,… | Cooldown & jeda saat rapat |

---

## 🧩 Layanan latar belakang

```bash
hydrabreak install-service     # daemon (+ telegram bila dikonfigurasi, + vision bila diaktifkan)
hydrabreak service-status
hydrabreak logs [daemon|telegram|vision]
hydrabreak uninstall-service
```

| OS | Backend | Lokasi |
|---|---|---|
| Linux | `systemd --user` | `~/.config/systemd/user/hydrabreak-*.service` |
| macOS | `launchd` | `~/Library/LaunchAgents/com.hydrabreak.*.plist` (log di `~/.local/share/hydrabreak/logs`) |
| Windows | folder Startup | `HydraBreak-*.vbs` (tanpa jendela, tanpa admin; log di folder data) |

Tanpa layanan, jalankan langsung `hydrabreak daemon`, `hydrabreak bot`, dan `hydrabreak vision run`, atau tekan `D` di TUI.

---

## 🧪 Pengujian & demo

```bash
./tests/smoke.sh                       # 53 uji end-to-end di direktori sementara
python3 vision/hydrabreak_vision.py selftest   # logika kamera dengan data sintetis (tanpa webcam)
hydrabreak demo seed 14 | demo clear   # data contoh untuk presentasi
```

`smoke.sh` menguji pencatatan, validasi input, keamanan kutip SQL, pengingat, fokus, jeda alami, auto-stop sesi, laporan, ekspor (termasuk isi sheet Excel), log aplikasi (normalisasi nama, rentang bersambung, buka/tutup, idle, pengecualian), serta jalur peringatan kamera. Uji ini lulus dengan backend `sqlite3` CLI maupun backend Python. Untuk eksperimen tanpa menyentuh data asli: `HYDRABREAK_HOME=/tmp/coba hydrabreak …`.

---

## 📁 Struktur proyek

```
HydraBreak/
├── bin/hydrabreak               # entry point CLI + dispatcher perintah
├── lib/
│   ├── core.sh                  # path, config, util waktu/format, akses SQLite (CLI / Python)
│   ├── platform.sh              # lapisan OS: notifikasi, idle, aplikasi aktif, layanan
│   ├── activity.sh              # pencatatan event, sesi kerja, fokus, state pengingat
│   ├── apps.sh                  # log aplikasi: normalisasi nama, rentang fokus, buka/tutup
│   ├── vision.sh                # jembatan Bash ↔ modul kamera
│   ├── reports.sh               # ringkasan & laporan teks
│   ├── exporter.sh / xlsx.sh    # ekspor JSON/Markdown & workbook Excel murni Bash
│   ├── notify.sh                # teks pengingat
│   ├── telegram.sh              # Bot API, perintah bot, laporan Telegram
│   ├── daemon.sh                # aliran sensor, pengingat, laporan terjadwal
│   └── tui.sh                   # dashboard & layar terpandu
├── vision/                      # modul kamera Python (+ requirements)
├── platform/windows/            # sensor.ps1 (idle & aplikasi), notify.ps1 (Toast)
├── db/schema.sql                # skema SQLite v2 + view ringkasan
├── config/config.example        # konfigurasi default (berkomentar)
├── systemd/                     # unit daemon, telegram, vision
├── share/                       # science.txt, launcher .desktop
├── tests/smoke.sh               # uji end-to-end
└── install.sh / uninstall.sh    # Linux · macOS · Windows
```

---

## 🔒 Privasi

- Semua data disimpan **lokal** di SQLite. Data hanya dikirim ke Telegram bila kamu mengaktifkannya sendiri.
- Deteksi aktivitas hanya membaca **durasi idle**. Tidak ada keylogging maupun pembacaan isi ketikan.
- Log aplikasi hanya mencatat **nama aplikasi**. Judul jendela opsional (`APP_TRACK_TITLES`), dan aplikasi sensitif bisa dikecualikan.
- Kamera: frame diproses **di memori lalu dibuang**. Tidak ada gambar/video yang disimpan atau dikirim; yang tercatat hanya angka (jarak, jumlah kedipan, status postur). Kamera mati secara default, bisa dijeda kapan saja, dan otomatis dilepas saat aplikasi rapat terbuka.

## ⚠️ Keterbatasan

- Deteksi kamera adalah **perkiraan** dan dipengaruhi cahaya, kacamata, sudut kamera, dan orang lain di frame. Postur dinilai relatif terhadap kalibrasi, bukan pengukuran klinis.
- Log aplikasi di GNOME Wayland butuh ekstensi *Window Calls*. Di macOS, judul jendela butuh izin Accessibility. Aplikasi UWP Windows tercatat sebagai "Aplikasi Windows (UWP)".
- Tombol aksi notifikasi: Linux butuh libnotify ≥ 0.7.10, macOS butuh `alerter`, Windows Toast tanpa tombol. Pencatatan selalu bisa lewat TUI, CLI, atau Telegram.
- Sesi kerja yang melewati tengah malam dihitung pada tanggal mulainya.

---

*HydraBreak — proyek Praktikum Sistem Operasi. Bash · SQLite · systemd/launchd · PowerShell · Python (OpenCV/MediaPipe) · Telegram Bot API.*
