<#
.SYNOPSIS
  Agrega el sidecar "bgutil-ytdlp-pot-provider" (PO Token) a la Container App, para intentar
  evitar el bloqueo de YouTube a IPs de centros de datos ("Sign in to confirm you're not a bot").

  - Mantiene los secretos y variables de entorno existentes.
  - Recursos totales: 0.75 vCPU / 1.5 GiB (solo mientras hay trafico; sigue en scale-to-zero).
  - No garantiza el desbloqueo: si sigue fallando, usar cookies o el backend en casa (docs/02).
#>
param(
    [string] $ResourceGroup = "rg-mimusica",
    [string] $AppName = "mimusica-api",
    [string] $Image = "ghcr.io/fredybarrera/mimusica-api:latest"
)
$ErrorActionPreference = "Continue"

$id = az containerapp show -n $AppName -g $ResourceGroup --query id -o tsv 2>$null
if (-not $id) { throw "No se encontro la Container App $AppName" }
$tpl = az containerapp show -n $AppName -g $ResourceGroup --query properties.template -o json 2>$null | ConvertFrom-Json

$envVars = @($tpl.containers[0].env | ForEach-Object {
    if ($_.secretRef) { @{ name = $_.name; secretRef = $_.secretRef } } else { @{ name = $_.name; value = $_.value } }
})

$body = @{ properties = @{ template = @{
    revisionSuffix = ("pot" + (Get-Date -Format "MMddHHmm"))
    containers = @(
        @{ name = $AppName; image = $Image; env = $envVars; resources = @{ cpu = 0.5; memory = "1Gi" } },
        @{ name = "pot-provider"; image = "brainicism/bgutil-ytdlp-pot-provider:latest"; resources = @{ cpu = 0.25; memory = "0.5Gi" } }
    )
    scale = @{ minReplicas = 0; maxReplicas = 1; rules = @(@{ name = "http"; http = @{ metadata = @{ concurrentRequests = "10" } } }) }
} } } | ConvertTo-Json -Depth 10

$tmp = New-TemporaryFile
Set-Content $tmp $body -Encoding utf8
try {
    az rest --method patch --url "https://management.azure.com$($id)?api-version=2024-03-01" --body "@$tmp" -o none
    if ($LASTEXITCODE -ne 0) { throw "Fallo la actualizacion" }
} finally { Remove-Item $tmp -ErrorAction SilentlyContinue }

Write-Host "Esperando la nueva revision..."
for ($i = 0; $i -lt 40; $i++) {
    $st = az containerapp show -n $AppName -g $ResourceGroup --query "{p:properties.provisioningState, r:properties.latestRevisionName, ready:properties.latestReadyRevisionName}" -o json 2>$null | ConvertFrom-Json
    if ($st.p -ne 'InProgress' -and $st.r -eq $st.ready) { break }
    Start-Sleep 10
}
az containerapp show -n $AppName -g $ResourceGroup --query "properties.template.containers[].{nombre:name, imagen:image, cpu:resources.cpu, memoria:resources.memory}" -o table 2>$null
Write-Host "Listo. Revision activa: $($st.ready)" -ForegroundColor Green
