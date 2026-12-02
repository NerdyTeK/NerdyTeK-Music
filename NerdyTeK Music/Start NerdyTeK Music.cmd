@echo off
rem Starts NerdyTeK Music (the little music bar that floats over your game). Double-click me.
rem It runs without a console window: look for the TeK button on the taskbar and the TeK icon by the clock.
where conhost.exe >nul 2>nul && (
  start "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0NerdyTeK Music.ps1"
) || (
  start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0NerdyTeK Music.ps1"
)
