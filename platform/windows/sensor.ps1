# HydraBreak - sensor Windows: idle, aplikasi di depan, daftar aplikasi terbuka.
# Dipanggil oleh daemon (Git Bash / WSL). Satu baris per sampel:
#   idle_detik <US> proses_aktif <US> judul <US> app1<RS>app2... <US> terkunci
# Hanya DURASI idle yang dibaca; isi ketikan tidak pernah dibaca.
param([int]$Interval = 5, [int]$Titles = 0, [switch]$Once)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class HbWin {
    [StructLayout(LayoutKind.Sequential)]
    struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder s, int n);
    public static uint IdleSeconds() {
        LASTINPUTINFO li = new LASTINPUTINFO();
        li.cbSize = (uint)Marshal.SizeOf(li);
        if (!GetLastInputInfo(ref li)) return 0;
        return unchecked((uint)Environment.TickCount - li.dwTime) / 1000;
    }
    public static uint ForegroundPid() {
        uint pid = 0;
        GetWindowThreadProcessId(GetForegroundWindow(), out pid);
        return pid;
    }
    public static string ForegroundTitle() {
        StringBuilder sb = new StringBuilder(512);
        GetWindowText(GetForegroundWindow(), sb, 512);
        return sb.ToString();
    }
}
"@

$US = [char]0x1f
$RS = [char]0x1e

function Get-Sample {
    $idle = [HbWin]::IdleSeconds()
    $app = ''; $title = ''; $locked = 0
    $fpid = [HbWin]::ForegroundPid()
    if ($fpid -gt 0) {
        $p = Get-Process -Id $fpid
        if ($p) { $app = $p.ProcessName }
    }
    if ($app -eq 'LockApp' -or $app -eq 'LogonUI') { $locked = 1 }
    if ($Titles -eq 1) { $title = ([HbWin]::ForegroundTitle()) -replace "[\t\r\n\x1e\x1f]", ' ' }
    $apps = (Get-Process | Where-Object { $_.MainWindowHandle -ne 0 } |
             Select-Object -ExpandProperty ProcessName -Unique) -join $RS
    return "$idle$US$app$US$title$US$apps$US$locked"
}

if ($Once) { [Console]::Out.WriteLine((Get-Sample)); exit 0 }

while ($true) {
    try {
        [Console]::Out.WriteLine((Get-Sample))
        [Console]::Out.Flush()
    } catch { exit 0 }   # pipa ditutup oleh daemon
    Start-Sleep -Seconds $Interval
}
