package com.mimusica.mimusica

import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import okhttp3.OkHttpClient
import okhttp3.RequestBody.Companion.toRequestBody
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.StreamingService.LinkType
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.AgeRestrictedContentException
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.GeographicRestrictionException
import org.schabi.newpipe.extractor.exceptions.PrivateContentException
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.localization.ContentCountry
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.playlist.PlaylistInfo
import org.schabi.newpipe.extractor.services.youtube.YoutubeParsingHelper
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.AudioTrackType
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import org.schabi.newpipe.extractor.stream.StreamType
import org.schabi.newpipe.extractor.MediaFormat
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Extraccion de audio EN EL TELEFONO con NewPipe Extractor (sin depender del servidor del PC).
 *
 * Canal "mimusica/extractor":
 *  - extract {url, audioBase, artPath, taskId, maxSeconds} -> {title, artist, duration, ext, art}
 *    Descarga el mejor audio (prefiere m4a/AAC, sin recodificar) a "audioBase.<ext>" y la caratula.
 *    Emite "progress" {taskId, done, total} mientras descarga.
 *  - playlist {url, maxItems} -> {is_playlist, title, uploader, entries[{url,title,duration}], truncated, max_items}
 */
class ExtractorChannel(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "mimusica/extractor")
    private val executor = Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler(this)
    }

    /** Error con un mensaje apto para mostrar al usuario. */
    private class UserError(message: String) : Exception(message)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "extract" -> run(result) {
                extract(
                    call.argument<String>("url")!!,
                    call.argument<String>("audioBase")!!,
                    call.argument<String>("artPath")!!,
                    call.argument<String>("taskId") ?: "",
                    (call.argument<Number>("maxSeconds") ?: 0).toLong(),
                )
            }
            "playlist" -> run(result) {
                playlist(call.argument<String>("url")!!, call.argument<Int>("maxItems") ?: 200)
            }
            else -> result.notImplemented()
        }
    }

    private fun run(result: MethodChannel.Result, block: () -> Any?) {
        executor.execute {
            try {
                ensureInit()
                val value = block()
                main.post { result.success(value) }
            } catch (t: Throwable) {
                val msg = friendly(t)
                main.post { result.error("EXTRACT", msg, t.javaClass.simpleName) }
            }
        }
    }

    private fun friendly(t: Throwable): String = when (t) {
        is UserError -> t.message!!
        is ReCaptchaException -> "YouTube pidió una verificación (captcha) a este teléfono. Intenta más tarde."
        is AgeRestrictedContentException -> "El video tiene restricción de edad"
        is GeographicRestrictionException -> "El video no está disponible en tu país"
        is PrivateContentException -> "El video es privado"
        is ContentNotAvailableException -> "El video no está disponible" + (t.message?.let { ": $it" } ?: "")
        is IOException -> "Error de red: ${t.message ?: t.javaClass.simpleName}"
        else -> t.message ?: t.javaClass.simpleName
    }

    // ------------------------------------------------------------------ una cancion

    private fun extract(url: String, audioBase: String, artPath: String, taskId: String, maxSeconds: Long): Map<String, Any?> {
        val info = StreamInfo.getInfo(url)
        if (info.streamType == StreamType.LIVE_STREAM || info.streamType == StreamType.AUDIO_LIVE_STREAM) {
            throw UserError("No se pueden descargar transmisiones en vivo")
        }
        if (maxSeconds > 0 && info.duration > maxSeconds) {
            throw UserError("El audio dura más de ${maxSeconds / 60} minutos")
        }
        val audio = pickAudio(info.audioStreams) ?: throw UserError("No se encontró un audio descargable")
        val ext = audio.format?.suffix ?: "m4a"
        val audioFile = File("$audioBase.$ext")
        download(audio.content, audioFile) { done, total -> progress(taskId, done, total) }

        var art: String? = null
        val thumb = info.thumbnails.maxByOrNull { it.height }?.url
        if (thumb != null) {
            try {
                download(thumb, File(artPath)) { _, _ -> }
                art = artPath
            } catch (_: Exception) {
                // La caratula es opcional.
            }
        }
        return mapOf(
            "title" to info.name,
            "artist" to info.uploaderName?.removeSuffix(" - Topic"),
            "duration" to info.duration.takeIf { it > 0 },
            "ext" to ext,
            "art" to art,
            "bitrate" to audio.averageBitrate,
            "codec" to audio.codec,
        )
    }

    /** Mejor audio descargable directo: pista original, m4a (AAC) si existe, mayor bitrate. */
    private fun pickAudio(streams: List<AudioStream>): AudioStream? {
        val direct = streams.filter { it.isUrl && it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP }
        val original = direct.filter { it.audioTrackType == null || it.audioTrackType == AudioTrackType.ORIGINAL }
            .ifEmpty { direct }
        val m4a = original.filter { it.format == MediaFormat.M4A }
        return (m4a.ifEmpty { original }).maxByOrNull { maxOf(it.averageBitrate, it.bitrate) }
    }

    private fun progress(taskId: String, done: Long, total: Long) {
        main.post { channel.invokeMethod("progress", mapOf("taskId" to taskId, "done" to done, "total" to total)) }
    }

    // ------------------------------------------------------------------ playlist

    private fun playlist(url: String, maxItems: Int): Map<String, Any?> {
        val service = NewPipe.getServiceByUrl(url)
        if (service.getLinkTypeByUrl(url) != LinkType.PLAYLIST) return mapOf("is_playlist" to false)

        val info = PlaylistInfo.getInfo(service, url)
        val items = info.relatedItems.toMutableList()
        var hasMore = info.hasNextPage()
        var page = info.nextPage
        while (hasMore && items.size <= maxItems) {
            val more = PlaylistInfo.getMoreItems(service, url, page)
            items += more.items
            hasMore = more.hasNextPage()
            page = more.nextPage
        }
        val truncated = items.size > maxItems || hasMore
        val entries = items.take(maxItems).filterIsInstance<StreamInfoItem>().map {
            mapOf("url" to it.url, "title" to it.name, "duration" to it.duration.takeIf { d -> d > 0 })
        }
        return mapOf(
            "is_playlist" to true,
            "title" to info.name,
            "uploader" to info.uploaderName,
            "entries" to entries,
            "unavailable" to 0,
            "truncated" to truncated,
            "max_items" to maxItems,
        )
    }

    // ------------------------------------------------------------------ descarga

    /**
     * Descarga a [dest] (via ".part"). Los videoplayback de YouTube se piden como hace NewPipe:
     * POST con cuerpo "x\0", por tramos con el parametro "range" (evita el limite de velocidad).
     */
    private fun download(url: String, dest: File, onProgress: (Long, Long) -> Unit) {
        dest.parentFile?.mkdirs()
        val part = File(dest.path + ".part")
        try {
            FileOutputStream(part).use { out ->
                val uri = Uri.parse(url)
                val clen = uri.getQueryParameter("clen")?.toLongOrNull()
                if (uri.path?.startsWith("/videoplayback") == true && clen != null) {
                    var pos = 0L
                    var rn = 1
                    var lastReport = 0L
                    while (pos < clen) {
                        val end = minOf(pos + CHUNK, clen) - 1
                        val chunkUrl = "$url&rn=${rn++}&range=$pos-$end"
                        val req = youtubeRequest(chunkUrl)
                        http.newCall(req).execute().use { r ->
                            if (!r.isSuccessful) throw IOException("HTTP ${r.code} al descargar el audio")
                            r.body.byteStream().use { input ->
                                val buf = ByteArray(64 * 1024)
                                while (true) {
                                    val n = input.read(buf)
                                    if (n < 0) break
                                    out.write(buf, 0, n)
                                    pos += n
                                    if (pos - lastReport > 256 * 1024) {
                                        lastReport = pos
                                        onProgress(pos, clen)
                                    }
                                }
                            }
                        }
                        if (pos <= end) throw IOException("Descarga incompleta")
                    }
                    onProgress(clen, clen)
                } else {
                    val req = okhttp3.Request.Builder().url(url).header("User-Agent", USER_AGENT).build()
                    http.newCall(req).execute().use { r ->
                        if (!r.isSuccessful) throw IOException("HTTP ${r.code} al descargar")
                        val total = r.body.contentLength()
                        var pos = 0L
                        var lastReport = 0L
                        r.body.byteStream().use { input ->
                            val buf = ByteArray(64 * 1024)
                            while (true) {
                                val n = input.read(buf)
                                if (n < 0) break
                                out.write(buf, 0, n)
                                pos += n
                                if (pos - lastReport > 256 * 1024) {
                                    lastReport = pos
                                    onProgress(pos, total)
                                }
                            }
                        }
                    }
                }
            }
            if (dest.exists()) dest.delete()
            if (!part.renameTo(dest)) throw IOException("No se pudo guardar el archivo")
        } finally {
            if (part.exists()) part.delete()
        }
    }

    private fun youtubeRequest(url: String): okhttp3.Request {
        val b = okhttp3.Request.Builder().url(url)
            .post(byteArrayOf(0x78, 0).toRequestBody())
            .header("Accept-Encoding", "identity")
        if (YoutubeParsingHelper.isVisionOsStreamingUrl(url)) {
            b.header("User-Agent", YoutubeParsingHelper.getVisionOsUserAgent(null))
        } else {
            b.header("User-Agent", USER_AGENT)
        }
        if (YoutubeParsingHelper.isWebStreamingUrl(url)) {
            b.header("Origin", "https://www.youtube.com")
                .header("Referer", "https://www.youtube.com")
                .header("Sec-Fetch-Dest", "empty")
                .header("Sec-Fetch-Mode", "cors")
                .header("Sec-Fetch-Site", "cross-site")
        }
        return b.build()
    }

    companion object {
        /** Mismo user agent que usa la app NewPipe. */
        const val USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:153.0) Gecko/20100101 Firefox/153.0"
        private const val CHUNK = 4L * 1024 * 1024

        val http: OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(20, TimeUnit.SECONDS)
            .readTimeout(60, TimeUnit.SECONDS)
            .build()

        @Volatile private var initialized = false

        @Synchronized
        fun ensureInit() {
            if (initialized) return
            NewPipe.init(OkHttpNewPipeDownloader, Localization("es", "CL"), ContentCountry("CL"))
            initialized = true
        }
    }

    /** Implementacion de red para NewPipe Extractor (como DownloaderImpl de NewPipe). */
    private object OkHttpNewPipeDownloader : Downloader() {
        override fun execute(request: Request): Response {
            val data = request.dataToSend()
            val body = when {
                data != null -> data.toRequestBody()
                request.httpMethod() == "POST" -> ByteArray(0).toRequestBody()
                else -> null
            }
            val b = okhttp3.Request.Builder()
                .method(request.httpMethod(), body)
                .url(request.url())
                .addHeader("User-Agent", USER_AGENT)
            request.headers().forEach { (name, values) ->
                b.removeHeader(name)
                values.forEach { b.addHeader(name, it) }
            }
            http.newCall(b.build()).execute().use { r ->
                if (r.code == 429) throw ReCaptchaException("reCaptcha Challenge requested", request.url())
                return Response(r.code, r.message, r.headers.toMultimap(), r.body.string(), r.request.url.toString())
            }
        }
    }
}
