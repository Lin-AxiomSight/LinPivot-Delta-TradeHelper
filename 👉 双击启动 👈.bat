@echo off
chcp 65001 >nul
cd /d "%~dp0"

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo 正在请求管理员权限...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

echo 正在启动助手...
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0main.ps1"
exit /b