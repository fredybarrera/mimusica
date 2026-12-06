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

# 5277 = 0x149D; estado 0A = escuchando.
$listening = (& $adb shell "cat /proc/net/tcp /proc/net/tcp6") -match ':149D [0-9A-F:]+ 0A '
if (-not $listening) {
    throw ("El servidor de Android Auto no esta iniciado. En el telefono: app Android Auto > menu (3 puntos) > " +
        "'Iniciar servidor de unidad principal'. Si no ves esa opcion, activa antes el modo desarrollador " +
        "(tocar 'Version' 10 veces).")
}

# El simulador se conecta al "servidor de unidad principal" del telefono por el puerto 5277.
& $adb forward tcp:5277 tcp:5277 | Out-Null
# En su propia ventana de consola: el simulador lee comandos de la consola y, sin una
# interactiva, se cierra apenas se conecta.
Start-Process -FilePath $dhu -WorkingDirectory (Split-Path $dhu)
Write-Host "Simulador abierto en otra ventana. Para terminar, cierra esa ventana (o escribe 'quit' en su consola)." -ForegroundColor Green
