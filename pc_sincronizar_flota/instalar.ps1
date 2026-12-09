# Taller Distrilógico · Instala en esta PC la sincronización de la flota (cada 10 minutos o al tocar "Sincronizar ahora", 06:00 a 23:00).
# Se puede volver a correr para cambiar los datos (por ejemplo, una clave nueva).
$ErrorActionPreference = 'Stop'
$origen = Split-Path -Parent $MyInvocation.MyCommand.Path
$dir = Join-Path $env:LOCALAPPDATA 'TallerFlota'
$tarea = 'Taller Distrilogico - Sincronizar flota'

Write-Host ''
Write-Host '=== Sincronizar la flota desde esta PC · Taller Distrilógico ===' -ForegroundColor Cyan
Write-Host 'Pegue cada dato con clic derecho (o Ctrl+V) y presione Enter.'
Write-Host ''
function Pedir([string]$texto, [bool]$obligatorio = $true) {
  while ($true) {
    $v = ([string](Read-Host $texto)).Trim()
    if ($v -or -not $obligatorio) { return $v }
    Write-Host '   Este dato es obligatorio.' -ForegroundColor Yellow
  }
}
$sitio = Pedir '1) Dirección del sistema del taller (la que abre en el navegador, ej. https://xxxx.pages.dev)'
$sitio = ($sitio -replace '#.*$', '').TrimEnd('/')
if ($sitio -notmatch '^https?://') { $sitio = 'https://' + $sitio }
$api = Pedir '2) Dirección de la API de flota (la que muestra los datos de las unidades)'
$clave = Pedir '3) Clave de la PC (en el sistema: Flota -> Sistema de flota -> Generar clave para la PC)'
$token = Pedir '4) Clave (token) de la API, solo si sistemas le dio una. Si no, presione Enter' $false

New-Item -ItemType Directory -Force -Path $dir | Out-Null
Copy-Item (Join-Path $origen 'sincronizar_flota.ps1'), (Join-Path $origen 'oculto.vbs') -Destination $dir -Force
function Cifrar([string]$t) { if ($t) { return ConvertFrom-SecureString (ConvertTo-SecureString $t -AsPlainText -Force) } else { return '' } }
[ordered]@{ sitio = $sitio; api = (Cifrar $api); clave = (Cifrar $clave); token = (Cifrar $token) } | ConvertTo-Json |
  Set-Content (Join-Path $dir 'configuracion.json') -Encoding UTF8

# Tarea programada: todos los días desde las 06:00, cada minuto durante 17 horas (hasta las 23:00). El programa
# solo sincroniza cada 10 minutos o cuando alguien toca "Sincronizar ahora"; los demás minutos solo pregunta.
# Si la PC estaba apagada a la hora, corre apenas se prenda.
$accion = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('"' + (Join-Path $dir 'oculto.vbs') + '"')
$diaria = New-ScheduledTaskTrigger -Daily -At '06:00'
$diaria.Repetition = (New-ScheduledTaskTrigger -Once -At '06:00' -RepetitionInterval (New-TimeSpan -Minutes 1) -RepetitionDuration (New-TimeSpan -Hours 17)).Repetition
$ajustes = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 8) -MultipleInstances IgnoreNew
$desc = 'Lee la API del sistema de flota y la manda al sistema del taller (Taller Distrilogico).'
try {
  $alEntrar = New-ScheduledTaskTrigger -AtLogOn -User ([Security.Principal.WindowsIdentity]::GetCurrent().Name)
  Register-ScheduledTask -TaskName $tarea -Action $accion -Trigger @($diaria, $alEntrar) -Settings $ajustes -Description $desc -Force | Out-Null
} catch {
  Register-ScheduledTask -TaskName $tarea -Action $accion -Trigger $diaria -Settings $ajustes -Description $desc -Force | Out-Null
}
Write-Host ''
Write-Host 'Instalado. Probando ahora mismo...' -ForegroundColor Cyan
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir 'sincronizar_flota.ps1') -Ahora
if ($LASTEXITCODE -eq 0) {
  Write-Host ''
  Write-Host 'LISTO: la flota se sincronizó. Desde ahora lo hace sola cada 10 minutos, o al momento con el botón "Sincronizar ahora" (06:00 a 23:00), mientras esta PC esté prendida.' -ForegroundColor Green
} else {
  Write-Host ''
  Write-Host 'La prueba falló (vea el mensaje de arriba). Corrija el dato y vuelva a abrir INSTALAR.bat.' -ForegroundColor Red
}
