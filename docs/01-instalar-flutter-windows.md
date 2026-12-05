# 1. Instalar Flutter y Android en Windows

Tiempo estimado: 30–45 minutos (la mayor parte es descarga). Espacio: ~12 GB.

Ya tienes instalados Git, Java, Python, Docker y Azure CLI. Falta **Android Studio** (trae el Android SDK) y **Flutter**.

---

## Paso 1: Activar el "Modo de programador" de Windows

Flutter usa enlaces simbólicos para los plugins, y Windows los permite solo en modo programador.

```powershell
start ms-settings:developers
```
Activa **Modo de programador** y acepta.

## Paso 2: Instalar Android Studio

1. Descárgalo desde https://developer.android.com/studio e instálalo con las opciones por defecto.
2. Ábrelo y completa el **Setup Wizard** en modo *Standard*. Esto descarga el Android SDK, Platform-Tools y el emulador.
3. Ve a **More Actions → SDK Manager → pestaña SDK Tools** y marca:
   - ✅ **Android SDK Command-line Tools (latest)** ← obligatorio para Flutter
   - ✅ Android SDK Build-Tools
   - ✅ Android SDK Platform-Tools
   
   Pulsa *Apply*.
4. (Recomendado) En **Plugins**, instala el plugin **Flutter**, que agrega también el de Dart.

## Paso 3: Instalar el SDK de Flutter

> ⚠️ **No lo instales en una ruta con espacios** (por ejemplo `C:\Users\Nombre Apellido`) ni en `C:\Program Files`. Usa `C:\dev\flutter`.

En PowerShell:

```powershell
New-Item -ItemType Directory -Force C:\dev | Out-Null
git clone https://github.com/flutter/flutter.git -b stable C:\dev\flutter
```

Agrega Flutter al PATH **de tu usuario**:

```powershell
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
[Environment]::SetEnvironmentVariable('Path', "$userPath;C:\dev\flutter\bin", 'User')
```

**Cierra y vuelve a abrir la terminal**, incluido VS Code si lo usas, y verifica:

```powershell
flutter --version
```

(La primera ejecución descarga el Dart SDK y tarda un par de minutos.)

## Paso 4: Revisar con `flutter doctor`

```powershell
flutter doctor --android-licenses   # acepta todas con "y"
flutter doctor
```

Debes ver ✅ en **Flutter**, **Android toolchain** y **Android Studio**. Los ❌ de *Chrome*, *Visual Studio* o *Windows* no importan: no los necesitamos.

**Si "Android toolchain" se queja de Java:** tu PATH tiene un Java de Oracle que no es el que espera Flutter. Indícale el JDK que trae Android Studio:

```powershell
flutter config --jdk-dir "C:\Program Files\Android\Android Studio\jbr"
```

## Paso 4b: Evitar rutas con espacios (problemas reales que encontramos)

Si tu usuario de Windows tiene un espacio en el nombre, las herramientas de Android fallan. Estos son los problemas que aparecen y cómo resolverlos:

| Problema | Solución |
|---|---|
| `cmdline-tools component is missing` | Android Studio → SDK Manager → SDK Tools → **Android SDK Command-line Tools** |
| `Android SDK location currently contains spaces` | SDK movido a `C:\Android\Sdk`, luego `flutter config --android-sdk C:\Android\Sdk` y la variable `ANDROID_HOME=C:\Android\Sdk` |
| `JdkImageTransform` / `javac` falla con rutas `C:\Users\Nombre Apellido\.gradle` | Variable de usuario **`GRADLE_USER_HOME=C:\gradle`** |
| `NDK 28.2... not installed` | `sdkmanager "ndk;28.2.13676358"` (en PowerShell, el `;` hay que pasarlo entre comillas dentro de `cmd /c '...'`) |
| `requires compileSdk 37` | `setup_android.ps1` lo ajusta en `android/app/build.gradle.kts` |

> Espacio en disco: el SDK, el NDK y Gradle ocupan ~8 GB en C:. Ten al menos **10 GB libres** antes de compilar.

## Paso 5: Preparar el teléfono Android

1. **Ajustes → Acerca del teléfono →** toca **Número de compilación** 7 veces. Se activan las *Opciones de desarrollador*.
2. **Ajustes → Sistema → Opciones de desarrollador →** activa **Depuración USB**.
3. Conecta el teléfono por USB-C y acepta el aviso *"¿Permitir depuración USB?"*.
4. Verifica:
   ```powershell
   flutter devices
   ```
   Tu teléfono debe aparecer en la lista.

> Alternativa sin cable: **Depuración inalámbrica** en las opciones de desarrollador, y luego `adb pair <ip:puerto>` y `adb connect <ip:puerto>`.

## Paso 6 (opcional): VS Code

Si prefieres VS Code a Android Studio para programar: instala la extensión **Flutter** (Dart Code). Con eso tienes depuración, *hot reload* y autocompletado.

---

✅ Con esto listo, sigue con [03-app-android.md](03-app-android.md).
