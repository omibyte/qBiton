@echo off
timeout /t 17 /nobreak > nul
start "" /min powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0qBiton.ps1"
timeout /t 3 /nobreak > nul
start "" "C:\Program Files\qBittorrent\qbittorrent.exe"
exit