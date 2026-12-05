<#
.SYNOPSIS
  Elimina TODOS los recursos de MiMusica en Azure (borra el resource group completo).

.EXAMPLE
  ./infra/destroy.ps1                               # pide confirmacion interactiva
  ./infra/destroy.ps1 -ConfirmName rg-mimusica      # confirmacion no interactiva
#>
param(
    [string] $ResourceGroup = "rg-mimusica",
    [string] $ConfirmName
)

$confirm = $ConfirmName
if (-not $confirm) {
    $confirm = Read-Host "Esto borra el resource group '$ResourceGroup' y todo su contenido. Escribe el nombre para confirmar"
}
if ($confirm -ne $ResourceGroup) { Write-Host "Cancelado: la confirmacion no coincide con '$ResourceGroup'."; exit 0 }

Write-Host "Suscripcion: $(az account show --query name -o tsv)"
az group delete --name $ResourceGroup --yes --no-wait
if ($LASTEXITCODE -ne 0) { throw "No se pudo iniciar la eliminacion" }
Write-Host "Eliminacion de '$ResourceGroup' iniciada (tarda unos minutos)." -ForegroundColor Green
