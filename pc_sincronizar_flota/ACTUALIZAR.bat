@echo off
rem Actualiza el programa de la flota ya instalado (no pide datos de nuevo)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0actualizar.ps1"
echo.
pause
