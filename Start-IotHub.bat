@echo off
rem Launcher IOT Hub - double-click file ini
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-IotHub.ps1" %*
pause
