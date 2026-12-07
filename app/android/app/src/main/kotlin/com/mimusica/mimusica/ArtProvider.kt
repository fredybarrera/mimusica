package com.mimusica.mimusica

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.File
import java.io.FileNotFoundException

/**
 * Entrega las caratulas (solo lectura) a Android Auto, que corre en otro proceso y no puede
 * abrir archivos privados de la app (file://). Uri: content://com.mimusica.mimusica.art/<archivo>
 *
 * Solo sirve archivos de la carpeta de caratulas; rechaza rutas y escritura.
 */
class ArtProvider : ContentProvider() {
    override fun onCreate() = true

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("Solo lectura")
        val name = uri.lastPathSegment ?: throw FileNotFoundException()
        if (name.contains('/') || name.contains('\\') || name.startsWith(".")) throw FileNotFoundException()
        // path_provider (getApplicationDocumentsDirectory) usa context.getDir("flutter").
        val dir = File(context!!.getDir("flutter", 0), "art").canonicalFile
        val file = File(dir, name).canonicalFile
        if (file.parentFile != dir || !file.isFile) throw FileNotFoundException()
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun getType(uri: Uri) = "image/jpeg"
    override fun query(uri: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): Cursor? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<String>?) = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<String>?) = 0
}
