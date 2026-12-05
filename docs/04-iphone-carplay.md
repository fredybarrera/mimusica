# 4. Guía futura: iPhone y CarPlay

Este documento reúne lo necesario para llevar MiMusica a iPhone. El código Flutter ya está pensado para ese momento:

- **Rutas relativas** en la base de datos (`Track.fileName`). En iOS la ruta absoluta del contenedor cambia en cada actualización, y guardar rutas absolutas rompería la biblioteca.
- **Formato m4a/AAC**, nativo en iOS. No hace falta convertir la biblioteca.
- **`MusicHandler`** (en `audio_handler.dart`) es la abstracción del reproductor. audio_service y just_audio ya soportan iOS: pantalla bloqueada, Centro de control y AirPods.
- El **backend no cambia**.

## Requisitos

| Requisito | Detalle | Costo |
|---|---|---|
| Mac con Xcode | Obligatorio para compilar iOS. Alternativa: compilación en la nube con **Codemagic** (plan gratuito con minutos de macOS mensuales) | US$0 con Codemagic |
| Apple Developer Program | Necesario para TestFlight, para que la app no caduque y para pedir el permiso de CarPlay | **US$99/año** |
| Sin cuenta paga | Firma gratuita con tu Apple ID: la app caduca cada 7 días (se puede renovar con AltStore o Sideloadly) | US$0 |

## Pasos técnicos

### 1. Generar la plataforma iOS
```bash
cd app
flutter create . --platforms ios --org com.mimusica
```

### 2. Audio en segundo plano (`ios/Runner/Info.plist`)
```xml
<key>UIBackgroundModes</key>
<array>
    <string>audio</string>
</array>
```
Con esto, la música sigue sonando con la pantalla bloqueada y aparece en el Centro de control.

### 3. Recibir links con "Compartir" (Share Extension)
En iOS, `receive_sharing_intent` requiere crear un **Share Extension** en Xcode:
- Target nuevo *Share Extension*, mismo **App Group** en la app y en la extensión, y configurar `AppGroupId` en el Info.plist.
- Guía oficial del plugin: https://pub.dev/packages/receive_sharing_intent (sección iOS).
- **Alternativa más simple:** un **Atajo de iOS** (Shortcuts) que reciba la URL desde la hoja de Compartir y la mande directo al backend con `POST /api/jobs`. Luego la app la descarga.

### 4. Importar archivos
`file_picker` funciona en iOS (app Archivos / iCloud Drive) sin cambios.

### 5. CarPlay
- **Pedir el permiso** a Apple: https://developer.apple.com/contact/carplay/ y elegir la categoría **Audio**. Las apps de audio suelen aprobarse. Requiere la cuenta de US$99.
- Una vez aprobado, agregar `com.apple.developer.carplay-audio` en `Runner.entitlements` y en el *provisioning profile*.
- Implementación: en apps de audio, CarPlay usa las plantillas `CPListTemplate` y `CPNowPlayingTemplate`. Hay dos opciones:
  - **`flutter_carplay`** (pub.dev): permite definir las listas (Aleatorio, Playlists, Canciones) desde Dart, reutilizando los métodos de `MusicHandler.getChildren()` y `playFromMediaId()`.
  - Escribir un `CPTemplateApplicationSceneDelegate` nativo en Swift, que llame a Flutter por un `MethodChannel`.
- **Mientras no llegue el permiso:** por Bluetooth el auto funciona igual (controles del volante y metadatos en pantalla), solo sin las listas en la pantalla de CarPlay.

### 6. Distribución
- **TestFlight:** `flutter build ipa`, subir con Transporter o Xcode, e invitarte como tester interno. Cada build dura 90 días y se renueva subiendo otra.
- **App Store:** no es viable con la función de descarga desde YouTube (va contra las reglas de la tienda). Usa TestFlight para uso personal.

## Diferencias a considerar

| Tema | Android (hoy) | iPhone (futuro) |
|---|---|---|
| Pantalla del auto | Android Auto (listo) | CarPlay (requiere permiso de Apple) |
| Compartir desde YouTube | Intent `SEND` (listo) | Share Extension o Atajo de iOS |
| Instalación | APK directo | TestFlight o firma de 7 días |
| Ahorro de batería | Ajuste "Sin restricciones" | No aplica (el modo de audio en segundo plano basta) |
| Almacenamiento | Carpeta privada de la app | Carpeta Documents. Opcional: activar `UIFileSharingEnabled` para ver los archivos en la app Archivos |

## Estimación de esfuerzo

| Tarea | Esfuerzo |
|---|---|
| Compilar y probar en iPhone (audio, pantalla bloqueada, playlists) | 0,5–1 día |
| Share Extension (o Atajo) | 0,5–1 día (Atajo: 1 hora) |
| CarPlay con `flutter_carplay` | 1–2 días, más la espera de aprobación de Apple |
| Publicar en TestFlight | 0,5 día |
