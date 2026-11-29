
@echo off
title UniXStudy - One Click Startup
cd /d "%~dp0"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0start_unixstudy.ps1"

echo.
echo UniXStudy launcher finished.
pause
