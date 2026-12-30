package com.josuexpositoacosta.soliciviajemoto

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.media.ExifInterface
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Una foto elegida con el selector de Android, sin permisos, ya pequeña (lib/features/negocios/foto_negocio.dart). Se dibuja de nuevo:
 * el JPEG que sale no lleva nada del original, tampoco dónde se tomó.
 */
class CanalFoto(private val contexto: Context, motor: FlutterEngine) {
    private val aparte = Executors.newSingleThreadExecutor()
    private val pantalla = Handler(Looper.getMainLooper())

    init {
        MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/foto")
            .setMethodCallHandler { llamada, respuesta ->
                if (llamada.method == "elegir") {
                    elegir(llamada.arguments as Int, respuesta)
                } else {
                    respuesta.notImplemented()
                }
            }
    }

    /** null si no eligió ninguna. */
    private fun elegir(tope: Int, respuesta: MethodChannel.Result) {
        val abierta = CanalTurno.pantalla ?: return respuesta.success(null)
        abierta.elegirFoto { se, uri ->
            when {
                !se -> respuesta.error("sin_selector", null, null)
                uri == null -> respuesta.success(null)
                else -> aparte.execute {
                    val foto = try {
                        reducir(uri, tope)
                    } catch (_: IOException) {
                        null
                    } catch (_: RuntimeException) {
                        // La app que la guarda no la da, o Android no la sabe leer.
                        null
                    } catch (_: OutOfMemoryError) {
                        null
                    }
                    pantalla.post { if (foto == null) respuesta.error("no_vale", null, null) else respuesta.success(foto) }
                }
            }
        }
    }

    private fun <T> leer(uri: Uri, como: (InputStream) -> T): T =
        (contexto.contentResolver.openInputStream(uri) ?: throw IOException()).use(como)

    private fun reducir(uri: Uri, tope: Int): ByteArray? {
        val medidas = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        leer(uri) { BitmapFactory.decodeStream(it, null, medidas) }
        val largo = max(medidas.outWidth, medidas.outHeight)
        if (largo <= 0) return null
        val giro = try {
            leer(uri) { girar(ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 0)) }
        } catch (_: IOException) {
            Matrix()
        }
        // Entera puede no caber en la memoria: se lee ya a la mitad, a la cuarta parte…
        var paso = 1
        while (largo / (paso * 2) >= LADOS.first()) paso *= 2
        val original = leer(uri) {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = paso })
        } ?: return null
        try {
            for (lado in LADOS) {
                val foto = dibujar(original, giro, lado)
                try {
                    for (calidad in CALIDADES) {
                        val sale = ByteArrayOutputStream()
                        foto.compress(Bitmap.CompressFormat.JPEG, calidad, sale)
                        if (sale.size() <= tope) return sale.toByteArray()
                    }
                } finally {
                    foto.recycle()
                }
            }
            return null
        } finally {
            original.recycle()
        }
    }

    /** Derecha, con [lado] como mucho en lo más largo y sobre blanco: un JPEG no tiene transparencia. */
    private fun dibujar(original: Bitmap, giro: Matrix, lado: Int): Bitmap {
        val escala = min(1f, lado.toFloat() / max(original.width, original.height))
        val como = Matrix(giro).apply { postScale(escala, escala) }
        val hueco = RectF(0f, 0f, original.width.toFloat(), original.height.toFloat())
        como.mapRect(hueco)
        como.postTranslate(-hueco.left, -hueco.top)
        val foto = Bitmap.createBitmap(
            max(1, hueco.width().roundToInt()),
            max(1, hueco.height().roundToInt()),
            Bitmap.Config.ARGB_8888,
        )
        Canvas(foto).apply {
            drawColor(Color.WHITE)
            drawBitmap(original, como, Paint(Paint.FILTER_BITMAP_FLAG))
        }
        return foto
    }

    /** Cómo la tenía la cámara: el giro va aparte de los puntos y al dibujarla se perdería. */
    private fun girar(orientacion: Int) = Matrix().apply {
        when (orientacion) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> setScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                setRotate(90f)
                postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_90 -> setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                setRotate(270f)
                postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_270 -> setRotate(270f)
        }
    }

    private companion object {
        val LADOS = intArrayOf(1024, 800, 640, 480, 320)
        val CALIDADES = intArrayOf(80, 65, 50)
    }
}
