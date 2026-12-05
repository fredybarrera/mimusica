<#
.SYNOPSIS
  Despliega MiMusica API en Azure Container Apps (plan de consumo, scale-to-zero) al minimo costo.

.DESCRIPTION
  Crea (o actualiza) los siguientes recursos:
    - Resource group
    - Container Apps Environment (consumo, sin Log Analytics para no generar costo de logs)
    - Container App: 0.5 vCPU / 1 GiB, min 0 / max 1 replica, ingress HTTPS publico
  La imagen se toma de GitHub Container Registry (gratis), no de Azure Container Registry (~US$5/mes).

.EXAMPLE
  ./infra/deploy.ps1 -Image ghcr.io/miusuario/mimusica-api:latest
  ./infra/deploy.ps1 -Image ghcr.io/miusuario/mimusica-api:latest -RegistryUser miusuario -RegistryToken ghp_xxx
#>
param(
    [Parameter(Mandatory = $true)] [string] $Image,
    [string] $ResourceGroup = "rg-mimusica",
    [string] $Location = "eastus",
    [string] $EnvironmentName = "cae-mimusica",
    [string] $AppName = "mimusica-api",
    [string] $ApiKey,                 # al crear: si no se indica, se genera. Al actualizar: rota la clave.
    [string] $RegistryUser,           # solo si el paquete de GHCR es privado
    [string] $RegistryToken           # PAT de GitHub con permiso read:packages
)

# Continue: en PowerShell 5.1 los avisos de az en stderr no deben abortar; los errores se validan con $LASTEXITCODE.
$ErrorActionPreference = "Continue"

function Invoke-Az {
    & az @args
    if ($LASTEXITCODE -ne 0) { throw "Fallo: az $($args -join ' ')" }
}

Write-Host "==> Verificando sesion de Azure" -ForegroundColor Cyan
$account = az account show --query "{name:name, id:id}" -o json 2>$null | ConvertFrom-Json
if (-not $account) { Write-Host "Inicia sesion primero: az login"; exit 1 }
Write-Host "    Suscripcion: $($account.name) ($($account.id))"

Write-Host "==> Extension containerapp y proveedores" -ForegroundColor Cyan
Invoke-Az extension add --name containerapp --upgrade --only-show-errors
Invoke-Az provider register --namespace Microsoft.App --wait
Invoke-Az provider register --namespace Microsoft.OperationalInsights --wait

Write-Host "==> Resource group $ResourceGroup ($Location)" -ForegroundColor Cyan
Invoke-Az group create --name $ResourceGroup --location $Location --tags app=mimusica -o none

Write-Host "==> Container Apps Environment $EnvironmentName" -ForegroundColor Cyan
$envExists = az containerapp env show -n $EnvironmentName -g $ResourceGroup --query name -o tsv 2>$null
if (-not $envExists) {
    # --logs-destination none: evita costo de Log Analytics. El streaming de logs
    # (az containerapp logs show --follow) sigue funcionando.
    Invoke-Az containerapp env create -n $EnvironmentName -g $ResourceGroup -l $Location `
        --logs-destination none -o none
}

$appExists = az containerapp show -n $AppName -g $ResourceGroup --query name -o tsv 2>$null
$generated = $false
if (-not $appExists -and -not $ApiKey) {
    $bytes = New-Object byte[] 32
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $ApiKey = [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    $generated = $true
}

$registryArgs = @()
if ($RegistryUser -and $RegistryToken) {
    $registryArgs = @("--registry-server", "ghcr.io", "--registry-username", $RegistryUser, "--registry-password", $RegistryToken)
}

if (-not $appExists) {
    Write-Host "==> Creando Container App $AppName" -ForegroundColor Cyan
    Invoke-Az containerapp create -n $AppName -g $ResourceGroup `
        --environment $EnvironmentName `
        --image $Image `
        --ingress external --target-port 8000 `
        --cpu 0.5 --memory 1.0Gi `
        --min-replicas 0 --max-replicas 1 `
        --scale-rule-name http --scale-rule-type http --scale-rule-http-concurrency 10 `
        --secrets "api-key=$ApiKey" `
        --env-vars "API_KEY=secretref:api-key" "MAX_DURATION_SECONDS=1200" "JOB_TTL_SECONDS=3600" `
        @registryArgs -o none
} else {
    Write-Host "==> Actualizando Container App $AppName" -ForegroundColor Cyan
    if ($ApiKey) {
        # Rotacion explicita de la clave (la nueva revision la toma al arrancar).
        Invoke-Az containerapp secret set -n $AppName -g $ResourceGroup --secrets "api-key=$ApiKey" -o none
        Write-Host "    API key actualizada."
    }
    if ($registryArgs.Count -gt 0) {
        Invoke-Az containerapp registry set -n $AppName -g $ResourceGroup --server ghcr.io `
            --username $RegistryUser --password $RegistryToken -o none
    }
    # El sufijo fuerza una nueva revision (y por lo tanto un yt-dlp recien actualizado).
    Invoke-Az containerapp update -n $AppName -g $ResourceGroup --image $Image `
        --revision-suffix ("r" + (Get-Date -Format "MMddHHmm")) -o none
}

$fqdn = az containerapp show -n $AppName -g $ResourceGroup --query properties.configuration.ingress.fqdn -o tsv
Write-Host ""
Write-Host "Listo." -ForegroundColor Green
Write-Host "  URL del backend : https://$fqdn"
Write-Host "  Prueba          : https://$fqdn/health"
if ($generated) {
    Write-Host "  API key         : $ApiKey" -ForegroundColor Yellow
    Write-Host "  Guardala en un gestor de contrasenas; la vas a ingresar en Ajustes de la app."
} else {
    Write-Host "  API key         : (sin cambios; para verla: az containerapp secret show -n $AppName -g $ResourceGroup --secret-name api-key --query value -o tsv)"
}
