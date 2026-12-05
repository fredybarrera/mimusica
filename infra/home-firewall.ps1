<#
.SYNOPSIS
  Permite que el telefono llegue al backend de MiMusica (puerto 8000) en este PC.
  EJECUTAR COMO ADMINISTRADOR.

  1. Marca tu red Wi-Fi de casa como "Privada" (es tu red de confianza).
  2. Regla A: puerto 8000 solo en redes Privadas y solo desde la subred local.
  3. Regla B: puerto 8000 solo desde direcciones de Tailscale (100.64.0.0/10), que son
     dispositivos autenticados en tu cuenta de Tailscale.
  En redes publicas (cafe, aeropuerto) el puerto queda cerrado para todos los demas.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File infra\home-firewall.ps1 -WifiName "NombreDeTuWifi"
#>
param([Parameter(Mandatory = $true)] [string] $WifiName)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { throw "Ejecuta este script en una PowerShell abierta como Administrador." }

Set-NetConnectionProfile -Name $WifiName -NetworkCategory Private
Write-Host "Red '$WifiName' marcada como Privada."

Get-NetFirewallRule -DisplayName 'MiMusica backend*' -ErrorAction SilentlyContinue | Remove-NetFirewallRule

New-NetFirewallRule -DisplayName 'MiMusica backend - red local' -Direction Inbound -Protocol TCP `
    -LocalPort 8000 -Action Allow -Profile Private -RemoteAddress LocalSubnet | Out-Null
New-NetFirewallRule -DisplayName 'MiMusica backend - Tailscale' -Direction Inbound -Protocol TCP `
    -LocalPort 8000 -Action Allow -Profile Any -RemoteAddress 100.64.0.0/10 | Out-Null

Get-NetFirewallRule -DisplayName 'MiMusica backend*' | Format-Table DisplayName, Enabled, Profile -AutoSize
Write-Host "Listo." -ForegroundColor Green
