package com.mimusica.mimusica

import android.content.Intent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

// audio_service necesita que la actividad principal extienda AudioServiceActivity
// para compartir el motor de Flutter con el servicio de reproduccion.
class MainActivity : AudioServiceActivity() {
    private var backup: BackupChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        backup = BackupChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        ExtractorChannel(flutterEngine.dartExecutor.binaryMessenger)
        LoudnessChannel(flutterEngine.dartExecutor.binaryMessenger)
    }

    @Deprecated("Necesario para el selector de documentos (SAF) en FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        backup?.onActivityResult(requestCode, resultCode, data)
    }
}
