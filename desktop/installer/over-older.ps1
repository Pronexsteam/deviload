# Puts the new installer over a version people already have, the way their own Deviload does it, on a clean Windows.
#   over-older.ps1 -Setup <new setup.exe> -From 2.19.0 -Before window|silent -Pictures <folder>
# window: the older one was put in by hand and its answer about the language is kept; silent: without a single window.
param([string]$Setup, [string]$From = '2.19.0', [string]$Before = 'window', [string]$Pictures = 'shots')
$ErrorActionPreference = 'Stop'
$Setup = (Resolve-Path $Setup).Path; New-Item $Pictures -ItemType Directory -Force | Out-Null; $Pictures = (Resolve-Path $Pictures).Path
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function Photo($name) {
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $p = New-Object Drawing.Bitmap $b.Width, $b.Height
  [Drawing.Graphics]::FromImage($p).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size); $p.Save("$Pictures\$From-$Before-$name.png")
}
function Titles { Get-Process | Where-Object { $_.MainWindowTitle } | ForEach-Object { "    window: $($_.ProcessName) | $($_.MainWindowTitle)" } }
function Entries {
  @(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -like 'Deviload*' })
}
function Place { (Entries | Select-Object -First 1).InstallLocation.Trim('"') }

$old = Join-Path $env:RUNNER_TEMP 'older-setup.exe'
curl.exe -sSfL --retry 4 -o $old "https://github.com/Pronexsteam/deviload/releases/download/v$From/Deviload-$From-setup.exe"
if ($LASTEXITCODE) { throw "no installer of $From" }
if ($Before -eq 'window') {
  $kept = 'HKCU:\Software\deviload\Deviload'; New-Item $kept -Force | Out-Null; Set-ItemProperty $kept 'Installer Language' '1033'
  $first = Start-Process $old -ArgumentList '/P' -PassThru
} else { $first = Start-Process $old -ArgumentList '/S' -PassThru }
if (-not $first.WaitForExit(180000)) { Titles; Photo 'old'; throw "$From did not install" }
"$From is in $(Place)"

# It runs once, so there is something of the person's to keep.
$exe = Join-Path (Place) 'deviload.exe'; $run = Start-Process $exe -PassThru; Start-Sleep 12
# The started process may hand over to another one and end, so what counts is that a Deviload is running.
if (-not (Get-Process deviload -ErrorAction SilentlyContinue)) { Titles; Photo 'old-run'; throw "$From does not start" }
"$From runs, the started process $(if ($run.HasExited) { "ended with $($run.ExitCode)" } else { 'stays' })"
$mark = "$env:APPDATA\com.deviload.desktop\kept.txt"; New-Item (Split-Path $mark) -ItemType Directory -Force | Out-Null; Set-Content $mark 'mine'
Get-Process deviload -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2

$time = [Diagnostics.Stopwatch]::StartNew(); $new = Start-Process $Setup -ArgumentList '/P', '/R', '/UPDATE' -PassThru
if (-not $new.WaitForExit(120000)) { Titles; Photo 'stuck'; throw 'the update waits for something' }
"the update took $([int]$time.Elapsed.TotalSeconds) s, exit $($new.ExitCode)"; Start-Sleep 12; Photo 'after'

$want = (Get-Item $Setup).VersionInfo.ProductVersion.Trim(); $now = (Get-Item (Join-Path (Place) 'deviload.exe')).VersionInfo.ProductVersion.Trim()
"deviload.exe $now, the installer brings $want"
if ($now -ne $want) { throw "still $now" }
if ((Entries).Count -ne 1) { throw "$((Entries).Count) entries in the list of programs" }
if (-not (Get-Process deviload -ErrorAction SilentlyContinue)) { throw 'the new version did not start by itself' }
if (-not (Test-Path $mark)) { throw 'the data of the person is gone' }
"fine: $From ($Before) became $now"
