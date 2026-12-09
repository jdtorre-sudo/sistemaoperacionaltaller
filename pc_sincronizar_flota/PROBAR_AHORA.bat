@echo off
rem Sincroniza la flota ahora mismo y muestra el resultado
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LOCALAPPDATA%\TallerFlota\sincronizar_flota.ps1" -Ahora
echo.
pause
