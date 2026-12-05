# 6. Extracción de audio en el teléfono

Desde la v0.3.0 la app obtiene el audio de un link **sin el servidor del PC**, usando
[NewPipe Extractor](https://github.com/TeamNewPipe/NewPipeExtractor), la librería de la app NewPipe.

## Modos (Ajustes → Extracción de audio)

| Modo | Qué hace |
|---|---|
| **Automático** (por defecto) | Extrae en el teléfono. Si falla y el servidor del PC está configurado, lo intenta con el servidor. |
| **Teléfono** | Solo en el teléfono; no necesita el PC. |
| **Servidor** | Solo el servidor del PC (yt-dlp), como antes. |

## Cómo funciona

1. `ExtractorChannel.kt` (canal `mimusica/extractor`) llama a `StreamInfo.getInfo(url)`.
2. Elige el audio de la pista original, prefiere **m4a/AAC** (el mismo formato que el servidor, sin recodificar) y el mayor bitrate.
3. Lo descarga como NewPipe: por tramos de 4 MB, con `POST` y el parámetro `range`, que evita que YouTube limite la velocidad. También descarga la carátula de mayor resolución.
4. La app limpia el título. En el teléfono solo se conoce el **canal** que subió el video, así que en títulos "Artista - Canción" se toma el artista del título.

Las playlists se leen en el teléfono con `PlaylistInfo` (con paginación), hasta 200 canciones. Cada audio puede durar hasta 4 horas.

## Mantenimiento

- YouTube cambia seguido. Cuando la extracción deje de funcionar, actualiza `NewPipeExtractor` en `app/android/app/build.gradle.kts` a la última versión de https://github.com/TeamNewPipe/NewPipeExtractor/releases y publica una versión nueva (tag `v*`). Mientras tanto, el modo **Automático** usa el servidor del PC si está encendido.
- `android/app/proguard-rules.pro` conserva las clases que la librería carga por reflexión. Sin esas reglas, la lectura de playlists falla en las compilaciones release.
- Licencia: NewPipe Extractor es **GPLv3**, por eso el repositorio también lo es.
