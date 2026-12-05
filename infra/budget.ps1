<#
.SYNOPSIS
  Crea una alerta de presupuesto mensual sobre el resource group de MiMusica.
  Envia correo al 80% del gasto real y al 100% del gasto pronosticado.
  El presupuesto NO detiene recursos: solo avisa.

.EXAMPLE
  ./infra/budget.ps1 -Email tu-correo@ejemplo.com -Amount 5
#>
param(
    [Parameter(Mandatory = $true)] [string] $Email,
    [decimal] $Amount = 5,
    [string] $ResourceGroup = "rg-mimusica",
    [string] $BudgetName = "budget-mimusica"
)

# Continue: en PowerShell 5.1 los avisos de az en stderr no deben abortar; los errores se validan con $LASTEXITCODE.
$ErrorActionPreference = "Continue"
$subId = az account show --query id -o tsv
if (-not $subId) { throw "Inicia sesion primero: az login" }

$start = (Get-Date -Day 1).ToString("yyyy-MM-01T00:00:00Z")
$end = (Get-Date -Day 1).AddYears(5).ToString("yyyy-MM-01T00:00:00Z")

$body = @{
    properties = @{
        category      = "Cost"
        amount        = $Amount
        timeGrain     = "Monthly"
        timePeriod    = @{ startDate = $start; endDate = $end }
        notifications = @{
            "Real80" = @{
                enabled = $true; operator = "GreaterThan"; threshold = 80
                thresholdType = "Actual"; contactEmails = @($Email)
            }
            "Pronostico100" = @{
                enabled = $true; operator = "GreaterThan"; threshold = 100
                thresholdType = "Forecasted"; contactEmails = @($Email)
            }
        }
    }
} | ConvertTo-Json -Depth 6

$tmp = New-TemporaryFile
Set-Content -Path $tmp -Value $body -Encoding utf8
try {
    $url = "https://management.azure.com/subscriptions/$subId/resourceGroups/$ResourceGroup/providers/Microsoft.Consumption/budgets/$($BudgetName)?api-version=2023-05-01"
    az rest --method put --url $url --body "@$tmp" -o none
    if ($LASTEXITCODE -ne 0) { throw "No se pudo crear el presupuesto" }
    Write-Host "Presupuesto '$BudgetName' de US`$$Amount/mes creado sobre $ResourceGroup." -ForegroundColor Green
} finally {
    Remove-Item $tmp -ErrorAction SilentlyContinue
}
