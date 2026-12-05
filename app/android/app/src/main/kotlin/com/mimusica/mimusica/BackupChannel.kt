package com.mimusica.mimusica

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FilterInputStream
import java.io.InputStream
import java.util.concurrent.Executors
import java.util.zip.Deflater
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * Respaldo de la biblioteca usando el selector de documentos de Android (SAF):
 * el usuario elige donde guardar o desde donde leer (Google Drive, carpeta del telefono, SD...).
 * Todo se hace por streaming: no se crea una copia temporal del zip ni se carga en memoria.
 *
 * Metodos (canal "mimusica/backup"):
 *  - export {fileName, jsonPath, musicDir, artDir} -> uri del archivo creado, o null si se cancelo
 *  - import {stagingDir} -> ruta de la carpeta con el respaldo extraido, o null si se cancelo
 * Eventos hacia Dart: progress {done, total} (bytes; total = -1 si se desconoce)
 */
class BackupChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    companion object {
        private const val REQ_EXPORT = 7301
        private const val REQ_IMPORT = 7302
        private const val BUFFER = 1 shl 16
    }

    private val channel = MethodChannel(messenger, "mimusica/backup")
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var pendingArgs: Map<String, Any?> = emptyMap()

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "export" && call.method != "import") {
            result.notImplemented()
            return
        }
        if (pending != null) {
            result.error("busy", "Ya hay un respaldo en curso", null)
            return
        }
        pending = result
        @Suppress("UNCHECKED_CAST")
        pendingArgs = (call.arguments as? Map<String, Any?>) ?: emptyMap()

        val intent = if (call.method == "export") {
            Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/zip")
                .putExtra(Intent.EXTRA_TITLE, pendingArgs["fileName"] as? String ?: "MiMusica-respaldo.zip")
        } else {
            // Algunos proveedores (p. ej. Drive) informan el zip como octet-stream.
            Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*")
                .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/zip", "application/octet-stream", "application/x-zip-compressed"))
        }
        activity.startActivityForResult(intent, if (call.method == "export") REQ_EXPORT else REQ_IMPORT)
    }

    /** Llamar desde Activity.onActivityResult. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQ_EXPORT && requestCode != REQ_IMPORT) return
        val result = pending ?: return
        val args = pendingArgs
        pending = null
        pendingArgs = emptyMap()

        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null) // cancelado por el usuario
            return
        }
        executor.execute {
            try {
                val value = if (requestCode == REQ_EXPORT) {
                    exportTo(uri, args)
                    uri.toString()
                } else {
                    importFrom(uri, args)
                }
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("backup_failed", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    private fun progress(done: Long, total: Long) {
        main.post { channel.invokeMethod("progress", mapOf("done" to done, "total" to total)) }
    }

    // ------------------------------------------------------------------ exportar

    private fun exportTo(uri: Uri, args: Map<String, Any?>) {
        val files = mutableListOf<Pair<File, String>>()
        files += File(args["jsonPath"] as String) to "library.json"
        for ((dirKey, prefix) in listOf("musicDir" to "music/", "artDir" to "art/")) {
            File(args[dirKey] as String).listFiles()?.filter { it.isFile }?.sortedBy { it.name }?.forEach {
                files += it to prefix + it.name
            }
        }
        val total = files.sumOf { it.first.length() }
        var done = 0L
        val buf = ByteArray(BUFFER)

        val raw = activity.contentResolver.openOutputStream(uri, "w")
            ?: throw IllegalStateException("No se pudo abrir el destino")
        ZipOutputStream(BufferedOutputStream(raw, BUFFER)).use { zip ->
            // El audio ya esta comprimido: sin compresion es mas rapido y casi igual de chico.
            zip.setLevel(Deflater.NO_COMPRESSION)
            for ((file, name) in files) {
                zip.putNextEntry(ZipEntry(name).apply { time = file.lastModified() })
                file.inputStream().use { input ->
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        zip.write(buf, 0, n)
                        done += n
                    }
                }
                zip.closeEntry()
                progress(done, total)
            }
        }
    }

    // ------------------------------------------------------------------ importar

    private class CountingInputStream(input: InputStream) : FilterInputStream(input) {
        var count = 0L
        override fun read(): Int = super.read().also { if (it >= 0) count++ }
        override fun read(b: ByteArray, off: Int, len: Int): Int =
            super.read(b, off, len).also { if (it > 0) count += it }
    }

    private fun sizeOf(uri: Uri): Long {
        activity.contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { c ->
            if (c.moveToFirst() && !c.isNull(0)) return c.getLong(0)
        }
        return -1
    }

    private fun importFrom(uri: Uri, args: Map<String, Any?>): String {
        val staging = File(args["stagingDir"] as String)
        staging.deleteRecursively()
        staging.mkdirs()
        val root = staging.canonicalPath + File.separator
        val total = sizeOf(uri)

        val raw = activity.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("No se pudo abrir el archivo")
        val counter = CountingInputStream(BufferedInputStream(raw, BUFFER))
        ZipInputStream(counter).use { zip ->
            var entry = zip.nextEntry
            while (entry != null) {
                val target = File(staging, entry.name)
                // Proteccion "zip slip": ninguna entrada puede escribir fuera de la carpeta.
                if (!target.canonicalPath.startsWith(root)) {
                    throw SecurityException("Respaldo invalido: ruta no permitida (${entry.name})")
                }
                if (entry.isDirectory) {
                    target.mkdirs()
                } else {
                    target.parentFile?.mkdirs()
                    target.outputStream().use { zip.copyTo(it, BUFFER) }
                }
                progress(counter.count, total)
                entry = zip.nextEntry
            }
        }
        if (!File(staging, "library.json").isFile) {
            staging.deleteRecursively()
            throw IllegalArgumentException("El archivo no es un respaldo de MiMusica")
        }
        return staging.absolutePath
    }
}
