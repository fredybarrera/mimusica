# 5. Actualizaciones sin computador y respaldo

## Respaldo (Ajustes → Respaldo)

- **Exportar** crea un `.zip` con la música, las carátulas, las playlists (con su orden) y los ajustes del servidor. El selector de Android te deja elegir el destino: **Google Drive**, *Descargas*, una tarjeta SD…
- **Restaurar** lee un `.zip` exportado y **combina** su contenido con la biblioteca actual. No borra nada y no duplica canciones (las compara por ID y por link de origen).
- Todo se hace por streaming: no se crean copias temporales del zip. Para restaurar necesitas espacio libre similar al tamaño del respaldo, que es aproximadamente lo que ocupa tu música.
- Mantén la app abierta mientras trabaja.
- El zip incluye la URL y la API key del backend. Guárdalo en un lugar privado.

Formato del zip: `library.json` (`format: "mimusica-backup"`, `version`, `tracks`, `playlists`, `settings`), más las carpetas `music/` y `art/`.

## Actualizaciones con GitHub Actions + Obtainium

```
git tag v0.3.0 && git push --tags
        │
        ▼
GitHub Actions (.github/workflows/android-release.yml)
  compila y prueba, firma con la clave del repo (secretos) y publica la Release con MiMusica-0.3.0.apk
        │
        ▼
Obtainium (en el teléfono) detecta la release nueva → "Actualizar" → los datos se conservan
```

### Configurar Obtainium (una vez)
1. Instala **Obtainium** desde https://github.com/ImranR98/Obtainium/releases (APK `app-arm64-v8a-release.apk`) o desde F-Droid.
2. En Obtainium, toca **Agregar app** y pega la URL del repositorio: `https://github.com/fredybarrera/mimusica`. Luego toca **Agregar**.
3. Toca **Instalar**. Desde ahí, Obtainium revisa periódicamente si hay versiones nuevas y te notifica.

### Publicar una versión nueva
```powershell
git commit -am "Descripción del cambio"
git tag v0.3.1
git push; git push --tags
```
En unos 8 minutos la release aparece en GitHub y Obtainium la ofrece. También se puede lanzar a mano desde **Actions → Android release → Run workflow**; en ese caso el APK queda como *artifact* y no se publica release.

## La clave de firma

- La app se firma con la clave en `%USERPROFILE%\.mimusica\mimusica-release.jks`. La contraseña está en `LEEME-clave.txt`, en la misma carpeta.
- En GitHub está guardada como secretos cifrados del repositorio (`KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`). **Nunca** se sube al código.
- **Respalda la carpeta `.mimusica`** en un lugar seguro (gestor de contraseñas, Drive privado, USB). Si se pierde la clave, la siguiente actualización obligará a desinstalar la app, y con ella la biblioteca (que se recupera desde un respaldo).
- Compilaciones locales: `app/android/key.properties` (excluido de git) apunta a esa clave. Sin ese archivo, Gradle firma con la clave de depuración.

## Cambio de clave (una sola vez, desde la clave de depuración)
Una app firmada con otra clave no se puede instalar encima de la anterior. Para cambiar de clave:
1. Instala la versión con respaldo firmada con la clave vieja: `adb install -r app\build\transicion\MiMusica-con-respaldo-clave-vieja.apk`.
2. **Ajustes → Respaldo → Exportar** (por ejemplo, a Google Drive).
3. Desinstala MiMusica.
4. Instala desde Obtainium (clave nueva).
5. **Ajustes → Respaldo → Restaurar.**
