# Taller Distrilógico · Cambia la tarea ya instalada para que sincronice cada 10 minutos (06:00 a 23:00).
# No vuelve a pedir los datos ni la clave: solo cambia la frecuencia de la tarea programada.
$ErrorActionPreference = 'Stop'
$origen = Split-Path -Parent $MyInvocation.MyCommand.Path
$dir = Join-Path $env:LOCALAPPDATA 'TallerFlota'
$tarea = 'Taller Distrilogico - Sincronizar flota'
Write-Host ''
Write-Host '=== Cambiar la frecuencia de la sincronización de la flota ===' -ForegroundColor Cyan
$t = Get-ScheduledTask -TaskName $tarea -ErrorAction SilentlyContinue
if (-not $t -or -not (Test-Path (Join-Path $dir 'configuracion.json'))) {
  Write-Host 'Esta PC todavía no tiene instalada la sincronización. Abra INSTALAR.bat.' -ForegroundColor Yellow
  exit 1
}
# Copia también la versión nueva del programa (no toca la configuración ni la clave guardadas)
Copy-Item (Join-Path $origen 'sincronizar_flota.ps1'), (Join-Path $origen 'oculto.vbs') -Destination $dir -Force
$diaria = New-ScheduledTaskTrigger -Daily -At '06:00'
$diaria.Repetition = (New-ScheduledTaskTrigger -Once -At '06:00' -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Hours 17)).Repetition
$ajustes = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 8) -MultipleInstances IgnoreNew
try {
  $alEntrar = New-ScheduledTaskTrigger -AtLogOn -User ([Security.Principal.WindowsIdentity]::GetCurrent().Name)
  Set-ScheduledTask -TaskName $tarea -Trigger @($diaria, $alEntrar) -Settings $ajustes | Out-Null
} catch {
  Set-ScheduledTask -TaskName $tarea -Trigger $diaria -Settings $ajustes | Out-Null
}
Write-Host 'Cambiado. Probando ahora mismo...' -ForegroundColor Cyan
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir 'sincronizar_flota.ps1') -Ahora
if ($LASTEXITCODE -eq 0) {
  Write-Host ''
  Write-Host 'LISTO: desde ahora la flota se sincroniza sola cada 10 minutos (06:00 a 23:00) mientras esta PC esté prendida.' -ForegroundColor Green
} else {
  Write-Host ''
  Write-Host 'La frecuencia quedó cambiada, pero la prueba falló (vea el mensaje de arriba).' -ForegroundColor Red
}
