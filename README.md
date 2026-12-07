# MiMusica

Reproductor de música personal para Android, pensado para el auto (Jeep Avenger con Uconnect 5 y Android Auto inalámbrico).

- 🎵 Música guardada en el teléfono: funciona **100 % offline**
- 🔒 Sigue sonando con la **pantalla bloqueada**; controles en la notificación y la pantalla de bloqueo
- 🚗 **Android Auto**: pestañas Inicio (Aleatorio y Agregadas recientemente), Playlists y Canciones; controles del volante; "Ok Google"
- ▶️ **Retoma donde quedó**: al subir al auto (o abrir la app) sigue la misma canción en el mismo segundo
- 🔊 **Volumen parejo**: mide cada canción (EBU R128) y la sube o baja al reproducir, sin tocar el archivo
- 📋 Playlists, reordenar arrastrando, cola editable, aleatorio, repetir, búsqueda, temporizador
- 🔗 **Audio desde un link**: Compartir → MiMusica desde YouTube, o pegar el link. Se extrae **en el teléfono** ([NewPipe Extractor](https://github.com/TeamNewPipe/NewPipeExtractor)); el servidor del PC (yt-dlp) queda como respaldo opcional
- 💾 m4a/AAC (~4 MB por canción) **sin recodificar**, con la calidad original

## Arquitectura

```
┌──────────────── Teléfono Android ───────────────┐        ┌──────── Azure (eastus) ────────┐
│ Flutter app                                     │        │ Container Apps (scale-to-zero) │
│  ├─ MusicHandler (just_audio + audio_service)   │  HTTPS │  FastAPI + yt-dlp + ffmpeg     │
│  │    └─ pantalla bloqueada · Bluetooth · AA    │ ─────► │  POST /api/jobs                │
│  ├─ SQLite: biblioteca y playlists              │ ◄───── │  GET  /api/jobs/{id}/audio     │
│  └─ Archivos m4a + carátulas (offline)          │        └────────────────────────────────┘
└─────────────────────────────────────────────────┘          Costo esperado: ~US$0/mes
```

## Estructura

| Carpeta | Contenido |
|---|---|
| `app/` | App Flutter (Android hoy; iOS a futuro) |
| `backend/` | API de extracción de audio (Python, Docker) |
| `infra/` | Scripts de Azure: despliegue, alerta de presupuesto, borrado |
| `docs/` | Guías paso a paso |

## Orden recomendado

1. [Instalar Flutter y Android en Windows](docs/01-instalar-flutter-windows.md)
2. [Backend: probar local y desplegar en Azure](docs/02-backend-y-azure.md)
3. [App Android: compilar, instalar, Android Auto](docs/03-app-android.md)
4. [Guía futura para iPhone y CarPlay](docs/04-iphone-carplay.md)
5. [Actualizaciones sin computador (Obtainium) y respaldo](docs/05-actualizaciones-y-respaldo.md)
6. [Extracción de audio en el teléfono](docs/06-extraccion-en-el-telefono.md)

## Inicio rápido

```powershell
# Backend local
docker build -t mimusica-api:local backend
docker run --rm -p 8000:8000 -e API_KEY=clave-local mimusica-api:local

# Azure
az login
./infra/deploy.ps1 -Image ghcr.io/<tu-usuario>/mimusica-api:latest
./infra/budget.ps1 -Email <tu-correo> -Amount 5

# App (requiere Flutter)
cd app; ./setup_android.ps1; flutter run
```

> Uso personal. Descarga solo contenido que tengas derecho a guardar (ver la nota en `docs/02-backend-y-azure.md`).

## Licencia

GPLv3 (ver `LICENSE`), porque la app incluye NewPipe Extractor, que es GPLv3.
