@echo off
rem Starts NerdyTeK Music (the little music bar that floats over WoW). Double-click me.
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0NerdyTeK Music.ps1"
