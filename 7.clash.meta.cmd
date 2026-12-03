@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 936 >nul 2>&1
cd /d "%~dp0"

if not exist "%~dp0clash.meta" (
  echo [错误] 未找到目录：%~dp0clash.meta
  pause
  exit /b 1
)

title Clash.Meta 一键启动 (Antigravity)

echo 是否执行IP更新？IP更新从服务端更新IP可解决连接问题。
echo 默认 7 秒内不选择，1~6 选择更新对应 ip 节点。
echo.

choice /C 1234567 /T 7 /D 7 /M "1:更新ip1  2:更新ip2  3:更新ip3  4:更新ip4  5:更新ip5  6:更新ip6  7:不更新"
if errorlevel 7 goto startcore
if errorlevel 6 goto ip6
if errorlevel 5 goto ip5
if errorlevel 4 goto ip4
if errorlevel 3 goto ip3
if errorlevel 2 goto ip2
if errorlevel 1 goto ip1

:ip6
start /wait "" "%~dp0clash.meta\ip_Update\ip_6.bat"
goto startcore
:ip5
start /wait "" "%~dp0clash.meta\ip_Update\ip_5.bat"
goto startcore
:ip4
start /wait "" "%~dp0clash.meta\ip_Update\ip_4.bat"
goto startcore
:ip3
start /wait "" "%~dp0clash.meta\ip_Update\ip_3.bat"
goto startcore
:ip2
start /wait "" "%~dp0clash.meta\ip_Update\ip_2.bat"
goto startcore
:ip1
start /wait "" "%~dp0clash.meta\ip_Update\ip_1.bat"
goto startcore

:startcore
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0App\antigravity_proxy.ps1" -Core 7
exit /b %ERRORLEVEL%
