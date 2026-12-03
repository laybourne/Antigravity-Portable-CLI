@echo off
setlocal EnableExtensions
chcp 65001 >nul 2>&1
cd /d "%~dp0"

title 一键更新 (Antigravity + Windows Terminal)

set "UPDATER=%~dp0App\update.ps1"

if not exist "%UPDATER%" (
    echo [错误] 未找到更新脚本：%UPDATER%
    pause
    exit /b 1
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%UPDATER%" %*
set "UPDATE_EXIT=%ERRORLEVEL%"

echo.
echo 按任意键退出...
pause >nul
exit /b %UPDATE_EXIT%