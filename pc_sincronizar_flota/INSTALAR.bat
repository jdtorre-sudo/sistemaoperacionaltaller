@echo off
rem Instala la sincronizacion de la flota en esta PC (Taller Distrilogico)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0instalar.ps1"
echo.
pause
