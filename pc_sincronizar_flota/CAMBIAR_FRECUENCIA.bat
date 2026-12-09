@echo off
rem Pasa la sincronizacion de la flota ya instalada a cada 10 minutos (no pide datos de nuevo)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0cambiar_frecuencia.ps1"
echo.
pause
