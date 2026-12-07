<#
.SYNOPSIS
  Genera la carpeta android/ del proyecto Flutter y aplica la configuracion de MiMusica
  (servicio de audio, Android Auto, "Compartir").

  Ejecutar UNA vez, desde la carpeta app/, despues de instalar Flutter:
    ./setup_android.ps1
#>
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw "Flutter no esta en el PATH. Ver docs/01-instalar-flutter-windows.md"
}

Write-Host "==> Generando plataforma Android" -ForegroundColor Cyan
flutter create . --platforms android --org com.mimusica --project-name mimusica
if ($LASTEXITCODE -ne 0) { throw "flutter create fallo" }

Write-Host "==> Aplicando configuracion de MiMusica" -ForegroundColor Cyan
Copy-Item android_overrides/app/src/main/AndroidManifest.xml android/app/src/main/AndroidManifest.xml -Force
New-Item -ItemType Directory -Force android/app/src/main/res/xml | Out-Null
Copy-Item android_overrides/app/src/main/res/xml/automotive_app_desc.xml android/app/src/main/res/xml/ -Force
New-Item -ItemType Directory -Force android/app/src/main/res/drawable | Out-Null
Copy-Item android_overrides/app/src/main/res/drawable/ic_stat_music.xml android/app/src/main/res/drawable/ -Force
New-Item -ItemType Directory -Force android/app/src/main/res/raw | Out-Null
Copy-Item android_overrides/app/src/main/res/raw/keep.xml android/app/src/main/res/raw/ -Force

$activity = Get-ChildItem android/app/src/main -Recurse -Filter MainActivity.kt | Select-Object -First 1
if (-not $activity) { throw "No se encontro MainActivity.kt" }
Copy-Item android_overrides/MainActivity.kt $activity.FullName -Force
Copy-Item android_overrides/BackupChannel.kt (Join-Path $activity.DirectoryName "BackupChannel.kt") -Force
Copy-Item android_overrides/ExtractorChannel.kt (Join-Path $activity.DirectoryName "ExtractorChannel.kt") -Force
Copy-Item android_overrides/LoudnessChannel.kt (Join-Path $activity.DirectoryName "LoudnessChannel.kt") -Force
Copy-Item android_overrides/ArtProvider.kt (Join-Path $activity.DirectoryName "ArtProvider.kt") -Force
# Nota: la carpeta android/ ya esta en git con lo necesario para la extraccion en el telefono
# (JitPack, desugaring, dependencias y proguard-rules.pro en android/app).

# receive_sharing_intent exige compileSdk >= 37.
$gradle = "android/app/build.gradle.kts"
(Get-Content $gradle -Raw).Replace(
    "compileSdk = flutter.compileSdkVersion",
    "compileSdk = maxOf(flutter.compileSdkVersion, 37)") | Set-Content $gradle -Encoding utf8 -NoNewline

# Quita el test de ejemplo que genera flutter create (no aplica a esta app).
Remove-Item test/widget_test.dart -ErrorAction SilentlyContinue

Write-Host "==> Descargando dependencias" -ForegroundColor Cyan
flutter pub get
if ($LASTEXITCODE -ne 0) { throw "flutter pub get fallo" }

Write-Host "==> Generando iconos" -ForegroundColor Cyan
dart run flutter_launcher_icons

Write-Host ""
Write-Host "Listo. Conecta el telefono y ejecuta: flutter run" -ForegroundColor Green
