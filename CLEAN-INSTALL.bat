@echo off
REM ============================================================================
REM  Girl Cafe Gun - Offline : CLEAN install (wipe old/broken files, reinstall)
REM
REM  Use this if a previous try left the game broken ("No connection...", white
REM  screen, no "Choose file" window, half-copied files). It deletes ALL old game
REM  data and installs everything fresh with the full translation and fixes.
REM
REM  Needs: GirlCafeGun.apk + GirlCafeGun-data.gcg next to this file, adb, and a
REM  device with ROOT (MuMu: enable Root in settings). ~11 GB free on the device.
REM
REM  Pick a specific device:  CLEAN-INSTALL.bat -Device 127.0.0.1:16448
REM ============================================================================
setlocal
echo.
echo  Girl Cafe Gun - Offline : CLEAN install
echo  ---------------------------------------
echo  This DELETES any existing Girl Cafe Gun data on the device and reinstalls.
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\clean-install.ps1" %*
echo.
echo  (press any key to close)
pause >nul
