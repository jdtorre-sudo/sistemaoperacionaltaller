# Taller Distrilógico · Sincronizar la flota desde esta PC
# Lee la API del sistema de flota (desde Ecuador sí entra) y manda los datos al sistema del taller
# (dirección /api/flota) con la clave de la PC. La tarea programada "Taller Distrilogico - Sincronizar flota"
# lo abre cada minuto de 06:00 a 23:00: sincroniza si pasaron 10 minutos desde la última vez o si alguien tocó
# "Sincronizar ahora" en el sistema (pregunta liviana que no toca el servidor de flota).
# Con -Ahora sincroniza a cualquier hora y muestra el resultado.
param([switch]$Ahora)
$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$log = Join-Path $dir 'registro.txt'

function Anotar([string]$t) {
  $l = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $t
  Add-Content -Path $log -Value $l -Encoding UTF8
  if ($Ahora) { Write-Host $l }
}
# Los datos de configuración están cifrados para este usuario de Windows (nadie más puede leerlos)
function Abrir($s) {
  if (-not $s) { return '' }
  $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR((ConvertTo-SecureString $s))
  try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}
function MotivoError($e) {
  $t = $null
  if ($e.ErrorDetails -and $e.ErrorDetails.Message) { $t = $e.ErrorDetails.Message }
  if ($t) { try { $m = ($t | ConvertFrom-Json).mensaje; if ($m) { return $m } } catch { } ; return $t }
  return $e.Exception.Message
}

try {
  $hora = (Get-Date).Hour
  if (-not $Ahora -and ($hora -lt 6 -or $hora -ge 23)) { exit 0 }
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  $cfg = Get-Content (Join-Path $dir 'configuracion.json') -Raw | ConvertFrom-Json
  $api = Abrir $cfg.api; $clave = Abrir $cfg.clave; $token = Abrir $cfg.token
  $sitio = ([string]$cfg.sitio).TrimEnd('/')
  $marca = Join-Path $dir 'ultimo_intento.txt'
  $motivo = ''
  if (-not $Ahora) {
    # ¿Ya pasaron 10 minutos desde el último intento?
    $toca = $true
    try { $ult = [datetime]::Parse(([string](Get-Content $marca -Raw)).Trim(), $null, [Globalization.DateTimeStyles]::RoundtripKind); if (((Get-Date) - $ult).TotalMinutes -lt 9.5) { $toca = $false } } catch { }
    if (-not $toca) {
      # Si no, ¿alguien tocó "Sincronizar ahora"? (si no hay internet, se intenta en el próximo minuto, sin anotar nada)
      try { $q = Invoke-RestMethod -Uri ($sitio + '/api/flota') -Method Get -Headers @{ 'X-Clave-Flota' = $clave } -TimeoutSec 20 -UseBasicParsing; if ($q.sincronizar) { $toca = $true; $motivo = ' · pedido desde el sistema' } } catch { }
      if (-not $toca) { exit 0 }
    }
  }
  Set-Content -Path $marca -Value ((Get-Date).ToString('o')) -Encoding ASCII
  $t0 = Get-Date

  # 1) Leer la API de flota
  $wc = New-Object Net.WebClient
  $wc.Encoding = [Text.Encoding]::UTF8
  $wc.Headers.Add('User-Agent', 'TallerDistrilogico-PC')
  if ($token) { $wc.Headers.Add('Authorization', 'Bearer ' + $token) }
  try { $datos = $wc.DownloadString($api) } catch { $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }; throw ('No se pudo leer la API de flota: ' + $ex.Message) }
  if ($datos -notmatch '"status"\s*:\s*"ok"') { throw 'La API de flota no respondió con status "ok" (revise la dirección).' }

  # 2) Mandar los datos al sistema del taller
  $bytes = [Text.Encoding]::UTF8.GetBytes($datos)
  $r = Invoke-RestMethod -Uri ($sitio + '/api/flota') -Method Post -Body $bytes -ContentType 'application/json; charset=utf-8' `
         -Headers @{ 'X-Clave-Flota' = $clave } -TimeoutSec 180 -UseBasicParsing
  $x = $r.resultado
  Anotar ('OK · {0} unidades · {1} nuevas · {2} km actualizados · {3} cambios de chofer ({4:N0} s){5}' -f $x.total, $x.nuevas, $x.km_actualizados, $x.cambios_chofer, ((Get-Date) - $t0).TotalSeconds, $motivo)
  $codigo = 0
} catch {
  Anotar ('ERROR · ' + (MotivoError $_))
  $codigo = 1
}
# El registro guarda solo las últimas 2000 líneas (unos 15 días)
try { $l = @(Get-Content $log -Encoding UTF8); if ($l.Count -gt 2000) { $l | Select-Object -Last 2000 | Set-Content $log -Encoding UTF8 } } catch { }
exit $codigo
