<#
.SYNOPSIS
  Sube la clave de firma de la app como secretos cifrados del repositorio en GitHub
  (KEYSTORE_BASE64 y KEYSTORE_PASSWORD), para que GitHub Actions firme los APK.
  La clave y la contrasena se leen de archivos locales: no quedan en el historial de la terminal.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File infra\set-signing-secrets.ps1 -Repo usuario/mimusica
#>
param(
    [Parameter(Mandatory = $true)] [string] $Repo,
    [string] $Keystore = (Join-Path $env:USERPROFILE ".mimusica\mimusica-release.jks"),
    [string] $KeyProperties
)

# En PowerShell 5.1, $PSScriptRoot no esta disponible en los valores por defecto de param().
if (-not $KeyProperties) {
    $KeyProperties = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "..\app\android\key.properties"
}

if (-not (Test-Path $Keystore)) { throw "No se encontro la clave: $Keystore" }
if (-not (Test-Path $KeyProperties)) { throw "No se encontro $KeyProperties" }

$password = (Get-Content $KeyProperties | Where-Object { $_ -like 'storePassword=*' }) -replace '^storePassword=', ''
if (-not $password) { throw "No se encontro storePassword en $KeyProperties" }

# --body en vez de pipe: PowerShell 5.1 agrega un salto de linea al texto enviado por pipe.
gh secret set KEYSTORE_BASE64 -R $Repo --body ([Convert]::ToBase64String([IO.File]::ReadAllBytes($Keystore)))
if ($LASTEXITCODE -ne 0) { throw "No se pudo guardar KEYSTORE_BASE64" }
gh secret set KEYSTORE_PASSWORD -R $Repo --body $password
if ($LASTEXITCODE -ne 0) { throw "No se pudo guardar KEYSTORE_PASSWORD" }

gh secret list -R $Repo
Write-Host "Secretos guardados en $Repo." -ForegroundColor Green
