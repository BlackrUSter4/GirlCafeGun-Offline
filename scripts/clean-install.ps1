<#
  clean-install.ps1 - wipe any old/broken Girl Cafe Gun data and do a clean, full install
  from the two distribution files, over adb.

  Use this when a previous attempt left the game in a bad state ("No connection...",
  stuck on a white screen, missing "Choose file" window, half-copied OBB, old account).
  It removes ALL of the game's data and reinstalls everything fresh, with the full
  translation, the connection fix, and the uncensor.

  What it does:
    1. finds adb + your device (MuMu emulator or a phone)
    2. WIPES: uninstalls the app (and its save), deletes the OBB and the external
       data folder - every old/partial file is gone
    3. installs GirlCafeGun.apk
    4. deploys GirlCafeGun-data.gcg (the OBB + all game files, incl. the English
       translation, love.u uncensor, and the local-server fix)
    5. launches the game

  Requirements:
    - GirlCafeGun.apk + GirlCafeGun-data.gcg in the same folder as this script's parent
      (the repo root), or pass -Apk / -Data.
    - adb (Android platform-tools) on PATH or at C:\platform-tools\adb.exe.
    - ROOT on the device. On MuMu Player: Settings > enable "Root". (Deploying the game
      files into Android/data needs root on Android 11+. No root? Use the in-APK installer
      instead - see HOW-TO-INSTALL.txt.)
    - ~11 GB free on the device during install.

  Usage:
    powershell -ExecutionPolicy Bypass -File clean-install.ps1
    powershell -ExecutionPolicy Bypass -File clean-install.ps1 -Device 127.0.0.1:16448
#>
[CmdletBinding()]
param(
    [string]$Device = "",
    [string]$Apk  = "",
    [string]$Data = "",
    [switch]$KeepLaunch   # (default launches at the end)
)
$ErrorActionPreference = "Stop"
$pkg = "com.biligameglobal.girlcafegungp"
$activity = "com.crasheye.client.api.unity3d.MainActivity"
$root = Split-Path $PSScriptRoot -Parent
if (-not $Apk)  { $Apk  = Join-Path $root "GirlCafeGun.apk" }
if (-not $Data) { $Data = Join-Path $root "GirlCafeGun-data.gcg" }

function Fail($m) { Write-Host "`nERROR: $m" -ForegroundColor Red; exit 1 }
if (-not (Test-Path $Apk))  { Fail "GirlCafeGun.apk not found at $Apk (pass -Apk)" }
if (-not (Test-Path $Data)) { Fail "GirlCafeGun-data.gcg not found at $Data (pass -Data)" }

# adb: require a real adb.exe (a 0-byte C:\Windows\System32\adb stub can shadow it).
$adb = $null
foreach ($c in @("C:\platform-tools\adb.exe", "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe")) {
    if (Test-Path $c) { $adb = $c; break }
}
if (-not $adb) { $g = Get-Command adb.exe -ErrorAction SilentlyContinue; if ($g -and $g.Source -like "*.exe") { $adb = $g.Source } }
if (-not $adb) { Fail "adb.exe not found. Install Android platform-tools (e.g. to C:\platform-tools)." }
Write-Host "adb: $adb" -ForegroundColor DarkGray

# device
if ($Device) { & $adb connect $Device *>$null }
$devs = (& $adb devices) -split "`n" | Where-Object { $_ -match "`tdevice$" } | ForEach-Object { ($_ -split "`t")[0] }
if (-not $Device) {
    if ($devs.Count -eq 0) { Fail "No device. Start MuMu (enable its ADB) or plug in your phone with USB debugging." }
    $Device = $devs[0]
    if ($devs.Count -gt 1) { Write-Warning "Multiple devices; using $Device. Pass -Device to choose." }
}
Write-Host "device: $Device" -ForegroundColor Cyan

# root check (needed to place files into Android/data on Android 11+)
$rootid = (& $adb -s $Device shell "su 0 id -u" 2>$null) -replace "\s",""
if ($rootid -ne "0") {
    Fail "This device has no root (su). Enable Root in MuMu settings and retry.`n   No root at all? Install the APK and use the in-APK 'Choose file' installer instead (HOW-TO-INSTALL.txt)."
}
$files = "/data/media/0/Android/data/$pkg/files"
$obbdir = "/sdcard/Android/obb/$pkg"

# space check (need ~11 GB free on /data during install)
$freeKb = ((& $adb -s $Device shell "df /data | tail -1" 2>$null) -split "\s+")[3]
if ($freeKb -match '^\d+$' -and [int64]$freeKb -lt 11000000) {
    Write-Warning "Device /data free is ~$([math]::Round([int64]$freeKb/1MB,1)) GB; ~11 GB is recommended. Continuing anyway."
}

Write-Host "`n[1/4] Wiping any old / broken install ..." -ForegroundColor Yellow
& $adb -s $Device shell "am force-stop $pkg" 2>$null | Out-Null
& $adb -s $Device uninstall $pkg 2>$null | Out-Null      # removes app + its save data
& $adb -s $Device shell "su 0 sh -c 'rm -rf $obbdir; rm -rf /data/media/0/Android/data/$pkg; rm -f /data/local/tmp/gcgdata.gcg'" 2>$null | Out-Null
Write-Host "    old OBB, data folder and save are gone." -ForegroundColor DarkGray

Write-Host "[2/4] Installing GirlCafeGun.apk ..." -ForegroundColor Yellow
& $adb -s $Device install "$Apk"
if ($LASTEXITCODE -ne 0) { Fail "APK install failed." }

Write-Host "[3/4] Deploying game data ($([math]::Round((Get-Item $Data).Length/1GB,2)) GB) - this is the long step ..." -ForegroundColor Yellow
& $adb -s $Device push "$Data" /data/local/tmp/gcgdata.gcg
if ($LASTEXITCODE -ne 0) { Fail "Pushing the data file failed (device out of space?)." }
# Unpack on-device as root: the .gcg is a tar of GCGDATA + obb/<main>.obb + files/...
# Run the shell steps from a pushed script file (avoids nested PowerShell/adb/sh quoting).
$deployLines = @(
    'cd /data/local/tmp'
    'rm -rf gcgx; mkdir gcgx; cd gcgx'
    'tar xf ../gcgdata.gcg || exit 11'
    "mkdir -p $obbdir $files"
    "cp obb/*.obb $obbdir/ || exit 12"
    "cp -a files/. $files/ || exit 13"
    "chown -R 2000:2000 $files $obbdir 2>/dev/null"
    "find $files $obbdir -type f -exec chmod 666 {} + 2>/dev/null"
    "find $files $obbdir -type d -exec chmod 771 {} + 2>/dev/null"
    'cd /data/local/tmp; rm -rf gcgx gcgdata.gcg'
    'echo DEPLOY_OK'
)
$sh = Join-Path $env:TEMP "gcg_deploy.sh"
[System.IO.File]::WriteAllText($sh, (($deployLines -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding $false))
& $adb -s $Device push $sh /data/local/tmp/gcg_deploy.sh *>$null
Remove-Item $sh -ErrorAction SilentlyContinue
$res = & $adb -s $Device shell "su 0 sh /data/local/tmp/gcg_deploy.sh"
if ($res -notmatch "DEPLOY_OK") { Fail "On-device unpack failed (code in output):`n$res" }
Write-Host "    OBB + game files (translation, love.u, local-server fix) deployed." -ForegroundColor DarkGray

if (-not $KeepLaunch) {
    Write-Host "[4/4] Launching ..." -ForegroundColor Green
    & $adb -s $Device shell "am start -n $pkg/$activity" 2>$null | Out-Null
}
Write-Host "`nDone. First launch shows a Terms screen -> 'Agree to all & start'." -ForegroundColor Green
Write-Host "At the title (server shows 'Local') tap New Account to play. Fully offline; no internet needed." -ForegroundColor Green
