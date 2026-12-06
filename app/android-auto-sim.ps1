<#
.SYNOPSIS
  Abre el simulador de pantalla de Android Auto (Desktop Head Unit) en el PC, usando el
  telefono conectado por USB. Sirve para probar MiMusica en "modo auto" sin salir de casa.

.DESCRIPTION
  Requisitos (una vez):
   - SDK: sdkmanager "extras;google;auto" (instala desktop-head-unit.exe).
   - En el telefono, app Android Auto > tocar "Version" 10 veces (modo desarrollador)
     > menu (3 puntos) > "Configuracion para desarrolladores" > "Fuentes desconocidas".
  Cada vez:
   - En ese mismo menu (3 puntos) de Android Auto: "Iniciar servidor de unidad principal".
   - Luego ejecutar este script.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File app\android-auto-sim.ps1
#>
param([string] $Sdk = $(if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "C:\Android\Sdk" }))

$adb = Join-Path $Sdk "platform-tools\adb.exe"
$dhu = Join-Path $Sdk "extras\google\auto\desktop-head-unit.exe"
if (-not (Test-Path $dhu)) { throw "No esta instalado el simulador. Ejecuta: sdkmanager `"extras;google;auto`"" }

$devices = & $adb devices | Select-String "\tdevice$"
if (-not $devices) { throw "No hay un telefono conectado por USB con depuracion USB activada." }

# El simulador se conecta al "servidor de unidad principal" del telefono por el puerto 5277.
& $adb forward tcp:5277 tcp:5277 | Out-Null
Write-Host "Abriendo el simulador de Android Auto... (cierra la ventana para terminar)" -ForegroundColor Green
Push-Location (Split-Path $dhu)
try { & $dhu } finally { Pop-Location; & $adb forward --remove tcp:5277 2>$null | Out-Null }
