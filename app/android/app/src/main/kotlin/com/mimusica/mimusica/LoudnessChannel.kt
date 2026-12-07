package com.mimusica.mimusica

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Mide el volumen percibido (loudness integrado, en LUFS) de un archivo de audio, segun
 * ITU-R BS.1770 / EBU R128: el mismo criterio que usan Spotify y YouTube para emparejar
 * volumenes. La app usa el resultado para subir o bajar cada cancion al reproducirla,
 * sin modificar el archivo.
 *
 * Canal "mimusica/loudness": measure({path}) -> Double (LUFS) o null si no se pudo medir.
 */
class LoudnessChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "mimusica/loudness")
    // 3 a la vez: el tiempo se va en el ida y vuelta con el decodificador (otro proceso),
    // no en el calculo, asi que en paralelo rinde ~3 veces mas.
    private val executor = Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "measure") return@setMethodCallHandler result.notImplemented()
            val path = call.argument<String>("path")
                ?: return@setMethodCallHandler result.error("ARGS", "Falta path", null)
            executor.execute {
                val lufs = try {
                    Loudness.measure(path)
                } catch (e: Throwable) {
                    null
                }
                main.post { result.success(lufs) }
            }
        }
    }
}

object Loudness {
    /** Decodifica el archivo completo a PCM y devuelve su loudness integrado (LUFS). */
    fun measure(path: String): Double? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return null
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val dec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec = dec
            dec.configure(format, null, null, 0)
            dec.start()

            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var isFloat = false
            var meter: Meter? = null
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            while (!outputDone) {
                // Entrega al decodificador todo lo que acepte, sin esperar.
                while (!inputDone) {
                    val i = dec.dequeueInputBuffer(0)
                    if (i < 0) break
                    val n = extractor.readSampleData(dec.getInputBuffer(i)!!, 0)
                    if (n < 0) {
                        dec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        dec.queueInputBuffer(i, 0, n, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
                // Vacia todas las salidas listas; solo espera (1 ms) cuando no hay ninguna.
                var o = dec.dequeueOutputBuffer(info, 1_000)
                while (o != MediaCodec.INFO_TRY_AGAIN_LATER) {
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val of = dec.outputFormat
                        sampleRate = of.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = of.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        isFloat = of.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                            of.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    } else if (o >= 0) {
                        val m = meter ?: Meter(sampleRate, channels).also { meter = it }
                        if (info.size > 0) {
                            val buf = dec.getOutputBuffer(o)!!
                            buf.position(info.offset)
                            buf.limit(info.offset + info.size)
                            val ordered = buf.slice().order(ByteOrder.LITTLE_ENDIAN)
                            if (isFloat) {
                                val fb = ordered.asFloatBuffer()
                                val arr = FloatArray(fb.remaining())
                                fb.get(arr)
                                for (v in arr) m.add(v.toDouble())
                            } else {
                                val sb = ordered.asShortBuffer()
                                val arr = ShortArray(sb.remaining())
                                sb.get(arr)
                                for (v in arr) m.add(v / 32768.0)
                            }
                        }
                        dec.releaseOutputBuffer(o, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            outputDone = true
                            break
                        }
                    }
                    o = dec.dequeueOutputBuffer(info, 0)
                }
            }
            return meter?.integrated()
        } finally {
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            codec?.release()
            extractor.release()
        }
    }

    /** Filtro biquad (forma directa I). */
    private class Biquad(
        private val b0: Double, private val b1: Double, private val b2: Double,
        private val a1: Double, private val a2: Double,
    ) {
        private var x1 = 0.0
        private var x2 = 0.0
        private var y1 = 0.0
        private var y2 = 0.0

        fun process(x: Double): Double {
            val y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    /**
     * Medidor BS.1770-4: ponderacion K (estante agudo + paso alto) por canal, bloques de 400 ms
     * con 75 % de solapamiento, puerta absoluta en -70 LUFS y puerta relativa a -10 LU.
     */
    private class Meter(sampleRate: Int, private val channels: Int) {
        private val shelf = Array(channels) { highShelf(sampleRate.toDouble()) }
        private val highPass = Array(channels) { highPass(sampleRate.toDouble()) }
        private val subLen = sampleRate / 10 // 100 ms
        private val sumSq = DoubleArray(channels)
        private var frameCount = 0
        private var ch = 0
        private val subBlocks = ArrayList<Double>() // energia media (sumada por canal) cada 100 ms

        fun add(sample: Double) {
            val y = highPass[ch].process(shelf[ch].process(sample))
            sumSq[ch] += y * y
            ch++
            if (ch == channels) {
                ch = 0
                frameCount++
                if (frameCount == subLen) {
                    // Canales 0-1 (L/R) con peso 1. En 5.1 se ignoran LFE y centro/surround: aproximacion.
                    var e = 0.0
                    for (c in 0 until minOf(channels, 2)) e += sumSq[c] / subLen
                    subBlocks.add(e)
                    sumSq.fill(0.0)
                    frameCount = 0
                }
            }
        }

        fun integrated(): Double? {
            if (subBlocks.size < 4) return null
            val blocks = DoubleArray(subBlocks.size - 3) { j ->
                (subBlocks[j] + subBlocks[j + 1] + subBlocks[j + 2] + subBlocks[j + 3]) / 4
            }
            fun lufs(e: Double) = -0.691 + 10 * log10(e)
            val absGated = blocks.filter { it > 0 && lufs(it) > -70 }
            if (absGated.isEmpty()) return null
            val relGate = lufs(absGated.average()) - 10
            val gated = absGated.filter { lufs(it) > relGate }
            return if (gated.isEmpty()) null else lufs(gated.average())
        }

        companion object {
            // Coeficientes de la ponderacion K, calculados para cualquier frecuencia de muestreo
            // (mismas constantes que pyloudnorm / libebur128).
            fun highShelf(fs: Double): Biquad {
                val g = 3.999843853973347
                val q = 0.7071752369554196
                val fc = 1681.974450955533
                val a = 10.0.pow(g / 40)
                val w0 = 2 * PI * fc / fs
                val alpha = sin(w0) / (2 * q)
                val c = cos(w0)
                val sa = 2 * sqrt(a) * alpha
                val a0 = (a + 1) - (a - 1) * c + sa
                return Biquad(
                    a * ((a + 1) + (a - 1) * c + sa) / a0,
                    -2 * a * ((a - 1) + (a + 1) * c) / a0,
                    a * ((a + 1) + (a - 1) * c - sa) / a0,
                    2 * ((a - 1) - (a + 1) * c) / a0,
                    ((a + 1) - (a - 1) * c - sa) / a0,
                )
            }

            fun highPass(fs: Double): Biquad {
                val q = 0.5003270373238773
                val fc = 38.13547087602444
                val w0 = 2 * PI * fc / fs
                val alpha = sin(w0) / (2 * q)
                val c = cos(w0)
                val a0 = 1 + alpha
                return Biquad((1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0, -2 * c / a0, (1 - alpha) / a0)
            }
        }
    }
}
