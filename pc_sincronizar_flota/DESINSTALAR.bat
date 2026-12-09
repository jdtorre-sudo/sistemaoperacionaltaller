@echo off
rem Quita la tarea programada y los datos guardados en esta PC
schtasks /Delete /TN "Taller Distrilogico - Sincronizar flota" /F
rmdir /S /Q "%LOCALAPPDATA%\TallerFlota"
echo Desinstalado.
pause
