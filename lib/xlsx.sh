# shellcheck shell=bash
# HydraBreak — ekspor Excel (.xlsx) tanpa dependensi Python/LibreOffice.
# File .xlsx = arsip ZIP berisi XML (Office Open XML / SpreadsheetML).
# XML baris data dibangun langsung oleh SQLite agar cepat untuk ribuan event.

# Indeks style (lihat hb_xlsx_styles)
#  1 header · 2 teks · 3 angka · 4 durasi [h]:mm · 5 tanggal · 6 tanggal+jam
#  7 persen · 8 judul · 9 catatan · 10 desimal · 11–15 baris TOTAL (teks/angka/durasi/persen/desimal)

# Nomor kolom → huruf (1 → A, 27 → AA)
hb_xlsx_col() {
    local n=$1 s="" r
    while (( n > 0 )); do
        r=$(( (n - 1) % 26 ))
        s=$(printf "\\$(printf '%03o' $((65 + r)))")$s
        n=$(( (n - 1) / 26 ))
    done
    printf '%s' "$s"
}

hb_xml_esc() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }

# Sel tunggal (untuk sheet Ringkasan)
hb_xs() { printf '<c r="%s" t="inlineStr" s="%s"><is><t xml:space="preserve">%s</t></is></c>' "$1" "${3:-2}" "$(hb_xml_esc "$2")"; }
hb_xn() { printf '<c r="%s" s="%s"><v>%s</v></c>' "$1" "${3:-3}" "$2"; }
hb_xd() { printf '<c r="%s" s="%s"><v>%s</v></c>' "$1" "${3:-4}" "$(awk -v s="$2" 'BEGIN{printf "%.10f", s/86400}')"; }
hb_xf() { printf '<c r="%s" s="%s"><f>%s</f></c>' "$1" "${3:-7}" "$(hb_xml_esc "$2")"; }

# Ekspresi SQL → sel XML. TYPE: s teks · n angka · d durasi(detik) · D tanggal · T tanggal+jam · p rasio · f desimal
hb_xlsx_cell_sql() {
    local col=$1 type=$2 expr=$3 ref style val
    ref="'$col'||(rn+1)"
    if [[ $type == s ]]; then
        echo "'<c r=\"'||$ref||'\" t=\"inlineStr\" s=\"2\"><is><t xml:space=\"preserve\">'||replace(replace(replace(COALESCE(CAST(($expr) AS TEXT),''),'&','&amp;'),'<','&lt;'),'>','&gt;')||'</t></is></c>'"
        return
    fi
    case $type in
        n) style=3;  val="($expr)" ;;
        d) style=4;  val="(($expr)/86400.0)" ;;
        D) style=5;  val="(julianday($expr)-2415018.5)" ;;
        T) style=6;  val="(julianday($expr)-2415018.5)" ;;
        p) style=7;  val="($expr)" ;;
        f) style=10; val="round(($expr),1)" ;;
    esac
    echo "CASE WHEN ($expr) IS NULL OR CAST(($expr) AS TEXT)='' THEN '' ELSE '<c r=\"'||$ref||'\" s=\"$style\"><v>'||$val||'</v></c>' END"
}

# hb_xlsx_table FILE "SQL" "Judul1|Judul2|…" "lebar1 lebar2 …" "tipe1 tipe2 …" "ekspr1|ekspr2|…" ["total1|total2|…"]
# total: label | sum | avg | ratio:<kolomA>:<kolomB> | (kosong)
hb_xlsx_table() {
    local file=$1 sql=$2 heads=$3 widths=$4 types=$5 exprs=$6 totals=${7:-}
    local -a H T E W TO
    IFS='|' read -r -a H <<< "$heads"
    IFS='|' read -r -a E <<< "$exprs"
    IFS='|' read -r -a TO <<< "$totals"
    read -r -a T <<< "$types"
    read -r -a W <<< "$widths"
    local n=${#H[@]} i col last cells="" rows
    last=$(hb_xlsx_col "$n")
    for ((i = 0; i < n; i++)); do
        col=$(hb_xlsx_col $((i + 1)))
        [[ -n $cells ]] && cells+=" || "
        cells+=$(hb_xlsx_cell_sql "$col" "${T[$i]}" "${E[$i]}")
    done
    rows=$(hb_sql "SELECT '<row r=\"'||(rn+1)||'\">' || $cells || '</row>'
                   FROM (SELECT ROW_NUMBER() OVER () AS rn, q.* FROM ($sql) q) ORDER BY rn;")
    local nrows=0
    [[ -n $rows ]] && nrows=$(printf '%s\n' "$rows" | wc -l | tr -d ' ')
    {
        echo '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        echo '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        echo "<dimension ref=\"A1:$last$((nrows + 1))\"/>"
        echo '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
        echo '<sheetFormatPr defaultRowHeight="15"/>'
        printf '<cols>'
        for ((i = 0; i < n; i++)); do printf '<col min="%d" max="%d" width="%s" customWidth="1"/>' $((i + 1)) $((i + 1)) "${W[$i]:-14}"; done
        printf '</cols>\n<sheetData>\n<row r="1" ht="30" customHeight="1">'
        for ((i = 0; i < n; i++)); do hb_xs "$(hb_xlsx_col $((i + 1)))1" "${H[$i]}" 1; done
        echo '</row>'
        [[ -n $rows ]] && printf '%s\n' "$rows"
        if (( nrows > 0 )) && [[ -n $totals ]]; then
            local tr=$((nrows + 2)) t s
            printf '<row r="%d">' "$tr"
            for ((i = 0; i < n; i++)); do
                col=$(hb_xlsx_col $((i + 1))); t=${TO[$i]:-}
                case ${T[$i]} in d) s=13 ;; p) s=14 ;; f) s=15 ;; *) s=12 ;; esac
                case $t in
                    label) hb_xs "$col$tr" "TOTAL" 11 ;;
                    sum) hb_xf "$col$tr" "SUM(${col}2:${col}$((nrows + 1)))" "$s" ;;
                    avg) hb_xf "$col$tr" "IFERROR(AVERAGE(${col}2:${col}$((nrows + 1))),\"\")" "$s" ;;
                    ratio:*) local a b; a=${t#ratio:}; b=${a#*:}; a=${a%%:*}
                             hb_xf "$col$tr" "IFERROR(MIN(1,$a$tr/$b$tr),\"\")" "$s" ;;
                    *) printf '<c r="%s" s="11"/>' "$col$tr" ;;
                esac
            done
            echo '</row>'
        fi
        echo '</sheetData>'
        (( nrows > 0 )) && echo "<autoFilter ref=\"A1:$last$((nrows + 1))\"/>"
        echo '<pageMargins left="0.5" right="0.5" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
        echo '<pageSetup orientation="landscape" fitToWidth="1" fitToHeight="0"/>'
        echo '</worksheet>'
    } > "$file"
}

# Sheet "Ringkasan": judul, metrik utama, tabel penyelesaian per aktivitas
hb_xlsx_summary_sheet() {
    local file=$1 s=$2 e=$3 title=$4 r period name=""
    hb_summary_totals "$s" "$e"
    [[ -n $USER_NAME ]] && name=" — $USER_NAME"
    if [[ $s == "$e" ]]; then period="Tanggal: $(hb_fmt_date_long "$s")"
    else period="Periode: $(hb_fmt_date_long "$s") – $(hb_fmt_date_long "$e") ($T_days hari)"; fi
    {
        echo '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        echo '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        echo '<sheetViews><sheetView workbookViewId="0" showGridLines="0"/></sheetViews>'
        echo '<sheetFormatPr defaultRowHeight="16"/>'
        echo '<cols><col min="1" max="1" width="36" customWidth="1"/><col min="2" max="4" width="16" customWidth="1"/></cols>'
        echo '<sheetData>'
        echo "<row r=\"1\" ht=\"26\" customHeight=\"1\">$(hb_xs A1 "💧 HydraBreak — $title$name" 8)</row>"
        echo "<row r=\"2\">$(hb_xs A2 "$period" 9)</row>"
        echo "<row r=\"3\">$(hb_xs A3 "Dibuat: $(date '+%Y-%m-%d %H:%M')" 9)</row>"
        echo "<row r=\"5\">$(hb_xs A5 Metrik 1)$(hb_xs B5 Nilai 1)</row>"
        r=6
        hb_xrow() { echo "<row r=\"$r\">$(hb_xs "A$r" "$1")$2</row>"; r=$((r + 1)); }
        hb_xrow "Sesi kerja tercatat"        "$(hb_xd "B$r" "$T_work_sec")"
        (( T_active_sec > 0 )) && hb_xrow "Estimasi waktu aktif" "$(hb_xd "B$r" "$T_active_sec")"
        hb_xrow "Jumlah sesi kerja"          "$(hb_xn "B$r" "$T_sessions")"
        hb_xrow "Hari aktif"                 "$(hb_xn "B$r" "$T_days_active")"
        local water_row=$r
        hb_xrow "Air diminum (ml)"           "$(hb_xn "B$r" "$T_water_ml")"
        if (( WATER_DAILY_GOAL_ML > 0 )); then
            hb_xrow "Target air periode (ml)" "$(hb_xn "B$r" $((WATER_DAILY_GOAL_ML * T_days)))"
            hb_xrow "Pencapaian target air"   "$(hb_xf "B$r" "IFERROR(MIN(1,B$water_row/B$((r - 1))),\"\")" 7)"
        fi
        hb_xrow "Sesi fokus selesai"         "$(hb_xn "B$r" "$T_focus_done")"
        hb_xrow "Sesi fokus dihentikan"      "$(hb_xn "B$r" "$T_focus_interrupted")"
        hb_xrow "Waktu fokus"                "$(hb_xd "B$r" "$T_focus_sec")"
        hb_xrow "Jeda mindful"               "$(hb_xn "B$r" "$T_break_done")"
        hb_xrow "Jeda alami (idle)"          "$(hb_xn "B$r" "$T_idle_breaks")"
        hb_xrow "Pengingat ditunda"          "$(hb_xn "B$r" "$T_snoozed")"
        hb_xrow "Pengingat dilewati"         "$(hb_xn "B$r" "$T_skipped")"
        [[ -n $T_energy_avg ]] && hb_xrow "Energi rata-rata (1–5)" "$(hb_xn "B$r" "$T_energy_avg" 10)"
        # Baris TOTAL tabel aktivitas = baris ini + 8 (1 kosong, 1 header, 5 aktivitas)
        hb_xrow "Konsistensi kebiasaan"      "$(hb_xf "B$r" "IF(C$((r + 8))>0,MIN(1,B$((r + 8))/C$((r + 8))),\"\")" 7)"
        r=$((r + 1))
        local h=$r
        echo "<row r=\"$h\">$(hb_xs "A$h" Aktivitas 1)$(hb_xs "B$h" Selesai 1)$(hb_xs "C$h" Pengingat 1)$(hb_xs "D$h" Penyelesaian 1)</row>"
        r=$((h + 1))
        local first=$r label d n
        for label in "Jeda mata 20-20-20:$T_eye_done:$T_eye_reminders" "Berdiri & bergerak:$T_move_done:$T_move_reminders" \
                     "Peregangan:$T_stretch_done:$T_stretch_reminders" "Cek postur:$T_posture_done:$T_posture_reminders" \
                     "Minum air:$T_water_count:$T_water_reminders"; do
            IFS=: read -r label d n <<< "$label"
            echo "<row r=\"$r\">$(hb_xs "A$r" "$label")$(hb_xn "B$r" "$d")$(hb_xn "C$r" "$n")$(hb_xf "D$r" "IF(C$r>0,MIN(1,B$r/C$r),\"\")" 7)</row>"
            r=$((r + 1))
        done
        local lastr=$((r - 1))
        echo "<row r=\"$r\">$(hb_xs "A$r" TOTAL 11)$(hb_xf "B$r" "SUM(B$first:B$lastr)" 12)$(hb_xf "C$r" "SUM(C$first:C$lastr)" 12)$(hb_xf "D$r" "IF(C$r>0,MIN(1,B$r/C$r),\"\")" 14)</row>"
        r=$((r + 2))
        echo "<row r=\"$r\">$(hb_xs "A$r" "Persentase = penyelesaian pengingat yang tercatat, bukan skor kesehatan medis." 9)</row>"
        r=$((r + 1))
        echo "<row r=\"$r\">$(hb_xs "A$r" "Detail: sheet Per Hari, Aktivitas, Sesi Kerja, serta Aplikasi & Kamera (bila ada datanya)." 9)</row>"
        echo '</sheetData>'
        echo '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
        echo '</worksheet>'
        unset -f hb_xrow
    } > "$file"
}

hb_xlsx_styles() {
    cat <<'XML'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="4">
  <numFmt numFmtId="164" formatCode="[h]:mm"/>
  <numFmt numFmtId="165" formatCode="dd/mm/yyyy"/>
  <numFmt numFmtId="166" formatCode="dd/mm/yyyy hh:mm"/>
  <numFmt numFmtId="167" formatCode="0.0"/>
</numFmts>
<fonts count="5">
  <font><sz val="11"/><name val="Calibri"/><family val="2"/></font>
  <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/><family val="2"/></font>
  <font><b/><sz val="16"/><color rgb="FF0E7490"/><name val="Calibri"/><family val="2"/></font>
  <font><i/><sz val="10"/><color rgb="FF6B7280"/><name val="Calibri"/><family val="2"/></font>
  <font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font>
</fonts>
<fills count="4">
  <fill><patternFill patternType="none"/></fill>
  <fill><patternFill patternType="gray125"/></fill>
  <fill><patternFill patternType="solid"><fgColor rgb="FF0E7490"/><bgColor indexed="64"/></patternFill></fill>
  <fill><patternFill patternType="solid"><fgColor rgb="FFE0F2FE"/><bgColor indexed="64"/></patternFill></fill>
</fills>
<borders count="3">
  <border><left/><right/><top/><bottom/><diagonal/></border>
  <border><left/><right/><top/><bottom style="thin"><color rgb="FFE5E7EB"/></bottom><diagonal/></border>
  <border><left/><right/><top style="thin"><color rgb="FF0E7490"/></top><bottom style="thin"><color rgb="FF0E7490"/></bottom><diagonal/></border>
</borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="16">
  <xf numFmtId="0"   fontId="0" fillId="0" borderId="0" xfId="0"/>
  <xf numFmtId="0"   fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
  <xf numFmtId="0"   fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="top"/></xf>
  <xf numFmtId="3"   fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
  <xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
  <xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left"/></xf>
  <xf numFmtId="166" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left"/></xf>
  <xf numFmtId="9"   fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
  <xf numFmtId="0"   fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>
  <xf numFmtId="0"   fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>
  <xf numFmtId="167" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
  <xf numFmtId="0"   fontId="4" fillId="3" borderId="2" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>
  <xf numFmtId="3"   fontId="4" fillId="3" borderId="2" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>
  <xf numFmtId="164" fontId="4" fillId="3" borderId="2" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>
  <xf numFmtId="9"   fontId="4" fillId="3" borderId="2" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>
  <xf numFmtId="167" fontId="4" fillId="3" borderId="2" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>
XML
}

# Label Indonesia di SQL
HB_SQL_DAYNAME="CASE strftime('%w', day) WHEN '0' THEN 'Minggu' WHEN '1' THEN 'Senin' WHEN '2' THEN 'Selasa' WHEN '3' THEN 'Rabu' WHEN '4' THEN 'Kamis' WHEN '5' THEN 'Jumat' ELSE 'Sabtu' END"
HB_SQL_TYPELABEL="CASE event_type WHEN 'water' THEN 'Minum air' WHEN 'eye' THEN 'Jeda mata 20-20-20' WHEN 'move' THEN 'Berdiri & bergerak' WHEN 'stretch' THEN 'Peregangan' WHEN 'posture' THEN 'Cek postur' WHEN 'break' THEN 'Jeda mindful' WHEN 'focus' THEN 'Sesi fokus' WHEN 'idle_break' THEN 'Jeda alami (idle)' WHEN 'mood' THEN 'Catatan energi' WHEN 'longwork' THEN 'Kerja lama tanpa jeda' WHEN 'vision' THEN 'Peringatan kamera' ELSE event_type END"
HB_SQL_STATUSLABEL="CASE status WHEN 'completed' THEN 'Selesai' WHEN 'skipped' THEN 'Dilewati' WHEN 'snoozed' THEN 'Ditunda' WHEN 'interrupted' THEN 'Dihentikan' WHEN 'notified' THEN 'Pengingat' WHEN 'detected' THEN 'Terdeteksi' ELSE status END"
HB_SQL_SOURCELABEL="CASE source WHEN 'cli' THEN 'CLI' WHEN 'tui' THEN 'TUI' WHEN 'telegram' THEN 'Telegram' WHEN 'notify' THEN 'Notifikasi' WHEN 'daemon' THEN 'Daemon' WHEN 'auto' THEN 'Otomatis' WHEN 'demo' THEN 'Demo' WHEN 'camera' THEN 'Kamera' ELSE source END"

hb_zip_dir() {
    # hb_zip_dir DIR OUT.xlsx — urutan: zip → PowerShell (.NET, khusus Windows) → Python
    local dir=$1 out=$2
    rm -f "$out"
    if hb_has zip; then
        (cd "$dir" && zip -q -X -r "$out" '[Content_Types].xml' _rels docProps xl)
    elif hb_is_windowsish; then
        # .NET ZipFile memakai '/' pada nama entri (wajib untuk .xlsx); Compress-Archive PS 5.1 tidak.
        HB_ZSRC=$(hb_native_path "$dir") HB_ZOUT=$(hb_native_path "$out") WSLENV="HB_ZSRC/u:HB_ZOUT/u${WSLENV:+:$WSLENV}" \
            hb_powershell -Command 'Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::CreateFromDirectory($env:HB_ZSRC, $env:HB_ZOUT)'
    elif hb_has python3; then
        python3 -I - "$dir" "$out" <<'PY'
import os, sys, zipfile
src, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(src):
        for f in files:
            p = os.path.join(root, f)
            z.write(p, os.path.relpath(p, src))
PY
    else
        hb_warn "Butuh 'zip' atau python3 untuk membuat .xlsx"; return 1
    fi
}

# hb_export_xlsx START END KIND JUDUL OUT
hb_export_xlsx() {
    local s=$1 e=$2 kind=$3 title=$4 out=$5 tmp n i SF
    local -a SHEETS
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/hydrabreak-xlsx.XXXXXX") || return 1
    mkdir -p "$tmp/_rels" "$tmp/docProps" "$tmp/xl/_rels" "$tmp/xl/worksheets"
    hb_xlsx_styles > "$tmp/xl/styles.xml"
    # _sheet NAMA → SF = file sheet berikutnya (tanpa subshell agar SHEETS tersimpan)
    _sheet() { SHEETS+=("$1"); SF="$tmp/xl/worksheets/sheet${#SHEETS[@]}.xml"; }

    # 1. Ringkasan
    _sheet Ringkasan
    hb_xlsx_summary_sheet "$SF" "$s" "$e" "${title//_/ }"

    # 2. Per Hari (dengan baris TOTAL berformula)
    _sheet "Per Hari"
    hb_xlsx_table "$SF" "$(hb_summary_sql "$s" "$e" | sed 's/;[[:space:]]*$//')" \
        "Tanggal|Hari|Sesi kerja|Waktu aktif|Air (ml)|Minum (kali)|Mata selesai|Pengingat mata|Mata %|Gerak selesai|Pengingat gerak|Gerak %|Peregangan|Pengingat peregangan|Postur|Pengingat postur|Fokus selesai|Waktu fokus|Jeda mindful|Jeda alami|Ditunda|Dilewati|Energi (1–5)" \
        "20 9 11 11 10 9 9 10 8 9 10 8 11 12 8 10 9 11 9 9 9 9 9" \
        "D s d d n n n n p n n p n n n n n d n n n n f" \
        "day|$HB_SQL_DAYNAME|work_sec|active_sec|water_ml|water_count|eye_done|eye_reminders|CASE WHEN eye_reminders>0 THEN MIN(1.0,eye_done*1.0/eye_reminders) END|move_done|move_reminders|CASE WHEN move_reminders>0 THEN MIN(1.0,move_done*1.0/move_reminders) END|stretch_done|stretch_reminders|posture_done|posture_reminders|focus_done|focus_sec|break_done|idle_breaks|snoozed|skipped|NULLIF(energy_avg,'')" \
        "label||sum|sum|sum|sum|sum|sum|ratio:G:H|sum|sum|ratio:J:K|sum|sum|sum|sum|sum|sum|sum|sum|sum|sum|avg"

    # 3. Aktivitas (tanpa baris 'pengingat terkirim' agar mudah dibaca)
    _sheet Aktivitas
    hb_xlsx_table "$SF" \
        "SELECT * FROM events WHERE date(created_at) BETWEEN '$s' AND '$e' AND status <> 'notified' ORDER BY created_at, id" \
        "Waktu|Aktivitas|Status|Jumlah (ml)|Durasi|Energi (1–5)|Sumber|Catatan" \
        "18 24 12 12 10 12 12 40" \
        "T s s n d n s s" \
        "created_at|$HB_SQL_TYPELABEL|$HB_SQL_STATUSLABEL|amount_ml|duration_sec|value|$HB_SQL_SOURCELABEL|replace(note,char(124),' — ')"

    # 4. Sesi Kerja
    _sheet "Sesi Kerja"
    hb_xlsx_table "$SF" \
        "SELECT started_at, ended_at, MAX(0, strftime('%s', COALESCE(ended_at, datetime('now','localtime'))) - strftime('%s', started_at)) AS dur, active_sec, source, note FROM work_sessions WHERE date(started_at) BETWEEN '$s' AND '$e' ORDER BY started_at" \
        "Mulai|Selesai|Durasi|Waktu aktif|Status|Sumber|Catatan" \
        "18 18 10 12 12 12 30" \
        "T T d d s s s" \
        "started_at|ended_at|dur|active_sec|CASE WHEN ended_at IS NULL THEN 'Berjalan' ELSE 'Selesai' END|$HB_SQL_SOURCELABEL|note" \
        "label||sum|sum|||"

    # 5–6. Aplikasi (bila ada data)
    if [[ -n $(hb_sql "SELECT 1 FROM app_usage WHERE date(started_at) BETWEEN '$s' AND '$e' UNION SELECT 1 FROM app_events WHERE date(created_at) BETWEEN '$s' AND '$e' LIMIT 1;") ]]; then
        _sheet Aplikasi
        hb_xlsx_table "$SF" \
            "SELECT a.*, a.focus_sec * 1.0 / NULLIF(SUM(a.focus_sec) OVER (), 0) AS share FROM ($(hb_apps_summary_sql "$s" "$e")) a ORDER BY a.focus_sec DESC" \
            "Aplikasi|Waktu di depan|Porsi|Kali fokus|Dibuka|Ditutup|Pertama dipakai|Terakhir dipakai" \
            "28 14 9 11 9 9 18 18" \
            "s d p n n n T T" \
            "app|focus_sec|share|focus_count|opens|closes|first_at|last_at" \
            "label|sum||sum|sum|sum||"
        _sheet "Log Aplikasi"
        hb_xlsx_table "$SF" \
            "SELECT started_at AS t, app, 'Fokus' AS kind, duration_sec AS dur, ended_at AS t2, title FROM app_usage
               WHERE date(started_at) BETWEEN '$s' AND '$e' AND duration_sec >= 5
             UNION ALL
             SELECT created_at, app, CASE event WHEN 'open' THEN 'Dibuka' ELSE 'Ditutup' END, NULL, NULL, NULL FROM app_events
               WHERE date(created_at) BETWEEN '$s' AND '$e'
             ORDER BY 1" \
            "Waktu|Aplikasi|Kejadian|Durasi|Sampai|Judul jendela" \
            "18 28 11 10 18 50" \
            "T s s d T s" \
            "t|app|kind|dur|t2|title"
    fi

    # 7. Kamera (bila ada data)
    if [[ -n $(hb_sql "SELECT 1 FROM vision_minutes WHERE substr(minute,1,10) BETWEEN '$s' AND '$e' LIMIT 1;") ]]; then
        _sheet Kamera
        hb_xlsx_table "$SF" \
            "SELECT v.day, v.present_min * 60 AS present_sec, v.blinks * 1.0 / NULLIF(v.present_min, 0) AS blink_rate, v.distance_cm,
                    v.bad_posture_ratio,
                    (SELECT COUNT(*) FROM events WHERE event_type='vision' AND date(created_at)=v.day) AS alerts,
                    (SELECT COUNT(*) FROM events WHERE event_type='eye' AND source='camera' AND date(created_at)=v.day) AS eye_cam
             FROM v_vision_daily v WHERE v.day BETWEEN '$s' AND '$e' ORDER BY v.day" \
            "Tanggal|Di depan layar|Kedipan / menit|Jarak rata-rata (cm)|Postur kurang baik|Peringatan kamera|Jeda mata (kamera)" \
            "20 14 14 18 16 16 16" \
            "D d f f p n n" \
            "day|present_sec|blink_rate|distance_cm|bad_posture_ratio|alerts|eye_cam" \
            "label|sum|avg|avg|avg|sum|sum"
    fi

    # 8. Log Perangkat (bila ada data)
    if [[ -n $(hb_sql "SELECT 1 FROM device_events WHERE date(created_at) BETWEEN '$s' AND '$e' LIMIT 1;") ]]; then
        _sheet "Log Perangkat"
        hb_xlsx_table "$SF" \
            "SELECT created_at,
                    CASE kind WHEN 'power' THEN 'Daya' WHEN 'screen' THEN 'Layar' WHEN 'presence' THEN 'Kehadiran'
                      WHEN 'usb' THEN 'USB' WHEN 'network' THEN 'Jaringan' WHEN 'battery' THEN 'Baterai' ELSE kind END AS kind_l,
                    CASE event WHEN 'boot' THEN 'Dinyalakan' WHEN 'shutdown' THEN 'Dimatikan' WHEN 'sleep' THEN 'Tidur (suspend)'
                      WHEN 'resume' THEN 'Bangun dari tidur' WHEN 'daemon_start' THEN 'Daemon mulai' WHEN 'daemon_stop' THEN 'Daemon berhenti'
                      WHEN 'lock' THEN 'Layar dikunci' WHEN 'unlock' THEN 'Layar dibuka' WHEN 'idle' THEN 'Mulai idle'
                      WHEN 'active' THEN 'Aktif kembali' WHEN 'plug' THEN 'Dicolok' WHEN 'unplug' THEN 'Dicabut'
                      WHEN 'connect' THEN 'Tersambung' WHEN 'disconnect' THEN 'Terputus' WHEN 'ac_on' THEN 'Charger dicolok'
                      WHEN 'ac_off' THEN 'Charger dicabut' WHEN 'low' THEN 'Baterai lemah' ELSE event END AS event_l,
                    detail
             FROM device_events WHERE date(created_at) BETWEEN '$s' AND '$e' ORDER BY created_at, id" \
            "Waktu|Kategori|Kejadian|Detail" \
            "18 14 24 40" \
            "T s s s" \
            "created_at|kind_l|event_l|detail"
    fi
    unset -f _sheet

    n=${#SHEETS[@]}
    {
        echo '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        echo '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        echo '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        echo '<Default Extension="xml" ContentType="application/xml"/>'
        echo '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        echo '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        for ((i = 1; i <= n; i++)); do
            echo "<Override PartName=\"/xl/worksheets/sheet$i.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        done
        echo '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
        echo '</Types>'
    } > "$tmp/[Content_Types].xml"
    cat > "$tmp/_rels/.rels" <<'XML'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
</Relationships>
XML
    cat > "$tmp/docProps/core.xml" <<XML
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<dc:title>HydraBreak — $(hb_xml_esc "$title") $s – $e</dc:title>
<dc:creator>HydraBreak $HB_VERSION</dc:creator>
<dcterms:created xsi:type="dcterms:W3CDTF">$(date -u '+%Y-%m-%dT%H:%M:%SZ')</dcterms:created>
</cp:coreProperties>
XML
    {
        echo '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        echo '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        echo '<bookViews><workbookView activeTab="0"/></bookViews>'
        echo '<sheets>'
        for ((i = 1; i <= n; i++)); do echo "<sheet name=\"${SHEETS[$((i - 1))]}\" sheetId=\"$i\" r:id=\"rId$i\"/>"; done
        echo '</sheets>'
        echo '<calcPr calcId="191029" fullCalcOnLoad="1"/>'
        echo '</workbook>'
    } > "$tmp/xl/workbook.xml"
    {
        echo '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        echo '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        for ((i = 1; i <= n; i++)); do
            echo "<Relationship Id=\"rId$i\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet$i.xml\"/>"
        done
        echo "<Relationship Id=\"rId$((n + 1))\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
        echo '</Relationships>'
    } > "$tmp/xl/_rels/workbook.xml.rels"

    hb_zip_dir "$tmp" "$out"
    local rc=$?
    rm -rf "$tmp"
    return $rc
}
