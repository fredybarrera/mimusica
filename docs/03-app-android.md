# 3. App Android: compilar, instalar y usar con Android Auto

Requisito: haber completado [01-instalar-flutter-windows.md](01-instalar-flutter-windows.md).

## Primera vez: generar el proyecto Android

```powershell
cd app
./setup_android.ps1
```

El script:
1. ejecuta `flutter create` para generar la carpeta `android/`,
2. copia la configuración de `android_overrides/`: el manifiesto con el servicio de audio, Android Auto y "Compartir", y la `MainActivity` de audio_service,
3. descarga las dependencias (`flutter pub get`).

> Si `flutter pub get` reporta conflictos de versiones, ejecuta `flutter pub upgrade --major-versions`.

## Desarrollo

```powershell
cd app
flutter run            # instala en el teléfono conectado, con hot reload
flutter test           # pruebas unitarias
flutter analyze        # revisión estática
```

## Generar el APK e instalarlo

```powershell
cd app
flutter build apk --release
# opcional: precargar la URL del backend
flutter build apk --release --dart-define=BACKEND_URL=https://mimusica-api.xxxx.eastus.azurecontainerapps.io
```

El APK queda en `app\build\app\outputs\flutter-apk\app-release.apk`.

> ⚠️ **Para actualizar, NO uses `flutter install`.** Ese comando **desinstala la app antes de instalarla**, y desinstalar en Android **borra la biblioteca, las playlists y los ajustes**.

Para instalar o actualizar **conservando los datos**:
- **Con cable:** `C:\Android\Sdk\platform-tools\adb.exe install -r build\app\outputs\flutter-apk\app-release.apk`
- **Sin cable:** copia el APK al teléfono y ábrelo; Android lo trata como una actualización. La primera vez pedirá permitir *instalar apps desconocidas* para el explorador de archivos.

`adb install -r` funciona mientras el APK esté firmado con la misma clave. Hoy es la clave de depuración de este PC: **si reinstalas Windows o compilas en otro equipo, la clave cambia** y Android obligará a desinstalar, perdiendo los datos. Antes de eso, crea un keystore propio y respáldalo (https://docs.flutter.dev/deployment/android#sign-the-app).

`flutter run` (desarrollo) también conserva los datos.

> El APK release se firma con la clave de depuración, que basta para uso personal. Si algún día lo distribuyes, crea un keystore propio (https://docs.flutter.dev/deployment/android#sign-the-app).

## Configurar Android Auto para una app instalada fuera de Play Store ⚠️

Android Auto **oculta** las apps que no vienen de Google Play. Hay que habilitarlas una sola vez:

1. En el teléfono: **Ajustes → Dispositivos conectados → Android Auto** (o busca "Android Auto" en Ajustes).
2. Baja hasta **Versión** y tócala **10 veces**. Acepta activar el **modo desarrollador**.
3. Menú ⋮ (arriba a la derecha) → **Configuración para desarrolladores** → activa **Fuentes desconocidas** (*Unknown sources*).
4. De vuelta en la configuración de Android Auto → **Personalizar menú / Selector de apps**: verifica que **MiMusica** esté marcada.
5. Sube al Jeep: MiMusica aparece en el selector de apps multimedia de la pantalla Uconnect.

En la pantalla del auto verás:
- **Aleatorio: toda la música**, para empezar con un toque.
- **Playlists**: tus listas, para elegir una y reproducir.
- **Canciones**: toda la biblioteca ordenada por título.

Los controles del volante (siguiente, anterior, pausa) y "Ok Google, pon *nombre de playlist o artista* en MiMusica" funcionan a través de la sesión de medios.

## Primer uso

1. **Ajustes:** pega la URL del backend y la API key, y toca *Guardar y probar conexión*.
2. **Agregar música:**
   - Desde YouTube: **Compartir → MiMusica**. La descarga empieza sola.
   - Pegando un link en la pestaña **Agregar**.
   - Desde archivos del teléfono: **Biblioteca → Importar**.
   - **Playlists completas:** comparte la playlist desde su pantalla en YouTube, no un video dentro de ella. La app muestra cuántas canciones tiene y cuánto pesa, y pide confirmación. Después descarga de a 2 canciones y crea, o actualiza, una playlist local con el mismo nombre y orden. Las canciones que ya tienes no se vuelven a descargar, así que compartir de nuevo la misma playlist solo baja las nuevas. Límite: 200 canciones (`MAX_PLAYLIST_ITEMS` en el backend). Mantén la app abierta mientras descarga.
3. **Playlists:** crea una, agrégale canciones, reordénalas arrastrando y desliza una canción para quitarla.
4. **Reproductor:** aleatorio, repetir (todo o una), cola editable y temporizador para pausar.

## Batería

Algunas marcas (Xiaomi, Samsung, Huawei, Oppo) cortan apps en segundo plano. Si la música se detiene sola con la pantalla bloqueada:
**Ajustes → Apps → MiMusica → Batería → Sin restricciones.**

## Formato y espacio

El backend entrega **m4a/AAC (~128 kbps)** copiando el stream original **sin recodificar**, así que no hay pérdida extra de calidad. Cada canción de 4 minutos ocupa ~4 MB, y 1.000 canciones ~4 GB. Los archivos importados desde el teléfono se copian tal como están.

## Estructura del código (`app/lib`)

| Archivo | Responsabilidad |
|---|---|
| `main.dart` | Arranque e inyección de dependencias (Provider) |
| `models.dart` | `Track`, `Playlist` y utilidades |
| `audio/audio_handler.dart` | **Abstracción del reproductor**: just_audio + audio_service, cola, aleatorio/repetir, navegación de Android Auto, búsqueda por voz y temporizador |
| `data/database.dart` | SQLite: canciones, playlists y su orden |
| `data/library.dart` | Archivos locales y estado de la biblioteca |
| `data/backend_client.dart` | Cliente HTTP del backend |
| `data/downloads.dart` | Flujo link → extracción → descarga → biblioteca |
| `data/settings.dart` | URL del backend y API key |
| `ui/*` | Pantallas: Biblioteca, Playlists, Agregar, Ajustes, Reproductor |

## Problemas conocidos o por verificar

- **Carátulas en la pantalla de Android Auto:** algunas versiones de Android Auto no muestran imágenes `file://` en las listas. La reproducción no se ve afectada; si pasa, se resuelve sirviendo las imágenes con un `ContentProvider`.
- **Cambios en la biblioteca con Android Auto abierto:** las listas del auto se actualizan al volver a entrar a la carpeta.
