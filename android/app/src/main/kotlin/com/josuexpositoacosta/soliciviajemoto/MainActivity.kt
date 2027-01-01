package com.josuexpositoacosta.soliciviajemoto

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import com.google.android.gms.auth.api.phone.SmsRetriever
import com.google.android.gms.common.api.ResolvableApiException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

/**
 * Mientras el conductor está disponible, el motor de Flutter sobrevive a la pantalla: si quitan la app de recientes, el
 * mismo Dart (y la misma sesión de Supabase) sigue trabajando bajo [ServicioTurno], y al volver a abrirla se reutiliza.
 * Sin servicio se destruye con la pantalla, como siempre.
 */
class MainActivity : FlutterActivity() {
    private var alResponder: (() -> Unit)? = null
    private var alLlamar: (() -> Unit)? = null
    private var alActivar: ((Boolean?) -> Unit)? = null
    private var alPreguntar: ((Boolean?, String?) -> Unit)? = null
    private var alElegir: ((Boolean, Uri?) -> Unit)? = null

    /** Se ve, aunque tenga algo encima. */
    var aLaVista = false
        private set

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Rehecha por Android, la orden es la de antes.
        if (savedInstanceState == null) mirarOrden(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        mirarOrden(intent)
    }

    private fun mirarOrden(orden: Intent) {
        if (orden.action == ServicioTurno.ABRIR_AYUDA) ServicioTurno.tocaronAyuda()
        CanalAvisos.mirarOrden(orden)
        AvisoPasos.mirarOrden(this, orden)
    }

    override fun onStart() {
        super.onStart()
        aLaVista = true
    }

    override fun onStop() {
        aLaVista = false
        super.onStop()
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        // Fuera del servicio, el motor de otra pantalla abierta no se comparte: se destruirá con ella.
        if (ServicioTurno.enMarcha || CanalTurno.pantalla == null) motores.get(MOTOR) else null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        CanalTurno.pantalla = this
        if (motores.get(MOTOR) === flutterEngine) return
        motores.put(MOTOR, flutterEngine)
        CanalTurno(applicationContext, flutterEngine)
        CanalGps(applicationContext, flutterEngine)
        CanalCompartir(applicationContext, flutterEngine)
        CanalRed(applicationContext, flutterEngine)
        CanalTelefono(applicationContext, flutterEngine)
        CanalActualizar(applicationContext, flutterEngine)
        CanalPago(applicationContext, flutterEngine)
        CanalSms(applicationContext, flutterEngine)
        CanalFoto(applicationContext, flutterEngine)
        CanalAvisos(applicationContext, flutterEngine)
        CanalPasos(applicationContext, flutterEngine)
        CanalSalir(applicationContext, flutterEngine)
        // El motor puede vivir más que esta pantalla: lo que sigue va con el contexto de la app.
        val contexto = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "soliciviajemoto/actividades")
            .setMethodCallHandler { llamada, respuesta ->
                val grupo = when (llamada.method) {
                    "avisar" -> AvisoActividad.Grupo.ACTIVIDADES
                    "avisarViajes" -> AvisoActividad.Grupo.VIAJES
                    else -> null
                }
                if (grupo != null) {
                    @Suppress("UNCHECKED_CAST")
                    AvisoActividad.programar(contexto, grupo, llamada.arguments as List<Map<String, Any>>)
                    respuesta.success(true)
                } else {
                    respuesta.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "soliciviajemoto/mapa")
            .setMethodCallHandler { llamada, respuesta ->
                if (llamada.method == "sitio") respuesta.success(sitioDelMapa(contexto)) else respuesta.notImplemented()
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        super.cleanUpFlutterEngine(flutterEngine)
        if (CanalTurno.pantalla === this) CanalTurno.pantalla = null
        if (!ServicioTurno.enMarcha && motores.get(MOTOR) === flutterEngine) motores.remove(MOTOR)
    }

    override fun shouldDestroyEngineWithHost(): Boolean =
        !(ServicioTurno.enMarcha && motores.get(MOTOR) === flutterEngine)

    /** Pide el permiso de notificaciones (Android 13 o más) y avisa al contestar, sea lo que sea. */
    fun pedirNotificaciones(alResponder: () -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return alResponder()
        this.alResponder?.invoke()
        this.alResponder = alResponder
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PEDIR_NOTIFICACIONES)
    }

    /** Pide el permiso de llamar, para salir del banco, y avisa al contestar, sea lo que sea. */
    fun pedirLlamar(alResponder: () -> Unit) {
        alLlamar?.invoke()
        alLlamar = alResponder
        requestPermissions(arrayOf(Manifest.permission.CALL_PHONE), PEDIR_LLAMAR)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        when (requestCode) {
            PEDIR_NOTIFICACIONES -> {
                alResponder?.invoke()
                alResponder = null
            }
            PEDIR_LLAMAR -> {
                alLlamar?.invoke()
                alLlamar = null
            }
            else -> super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    /** El cuadro de Google para la «Precisión de ubicación»: true si aceptó, false si no, null si no se pudo enseñar. */
    fun activarPrecision(fallo: ResolvableApiException, alContestar: (Boolean?) -> Unit) {
        if (alActivar != null) return alContestar(null)
        alActivar = alContestar
        try {
            fallo.startResolutionForResult(this, PEDIR_PRECISION)
        } catch (_: IntentSender.SendIntentException) {
            alActivar = null
            alContestar(null)
        }
    }

    /**
     * La pregunta de Android para leer un SMS, ya comprobada en [EsperaSms]: true y el texto si la persona lo permitió, false si
     * no, null si no se pudo enseñar.
     */
    fun preguntarSms(pregunta: Intent, alContestar: (Boolean?, String?) -> Unit) {
        if (alPreguntar != null) return alContestar(null, null)
        alPreguntar = alContestar
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(pregunta, PEDIR_SMS)
        } catch (_: ActivityNotFoundException) {
            responderSms(null, null)
        } catch (_: SecurityException) {
            responderSms(null, null)
        }
    }

    private fun responderSms(permitio: Boolean?, texto: String?) {
        val responder = alPreguntar
        alPreguntar = null
        responder?.invoke(permitio, texto)
    }

    /** El selector de fotos de Android, que no pide permiso: false si no se pudo abrir y, si eligió una, cuál. */
    fun elegirFoto(alContestar: (Boolean, Uri?) -> Unit) {
        // Dos toques seguidos: el selector ya está abierto y contesta al primero.
        if (alElegir != null) return alContestar(true, null)
        alElegir = alContestar
        val suelta = Intent(Intent.ACTION_GET_CONTENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE)
        val selectores = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            listOf(Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*"), suelta)
        } else {
            listOf(suelta)
        }
        for (selector in selectores) {
            try {
                @Suppress("DEPRECATION")
                startActivityForResult(selector, PEDIR_FOTO)
                return
            } catch (_: ActivityNotFoundException) {
                // Este teléfono no trae ese.
            }
        }
        responderFoto(false, null)
    }

    private fun responderFoto(se: Boolean, uri: Uri?) {
        val responder = alElegir
        alElegir = null
        responder?.invoke(se, uri)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            PEDIR_PRECISION -> {
                alActivar?.invoke(resultCode == RESULT_OK)
                alActivar = null
            }
            PEDIR_SMS -> {
                val permitio = resultCode == RESULT_OK
                val texto = if (permitio) data?.getStringExtra(SmsRetriever.EXTRA_SMS_MESSAGE) else null
                data?.removeExtra(SmsRetriever.EXTRA_SMS_MESSAGE)
                responderSms(permitio, texto)
            }
            PEDIR_FOTO -> responderFoto(true, if (resultCode == RESULT_OK) data?.data else null)
            else -> super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onDestroy() {
        // Nadie va a contestar ya: que Dart no se quede esperando.
        alResponder?.invoke()
        alResponder = null
        alLlamar?.invoke()
        alLlamar = null
        alActivar?.invoke(null)
        alActivar = null
        responderSms(null, null)
        responderFoto(true, null)
        super.onDestroy()
    }

    private companion object {
        const val MOTOR = "app"
        const val PEDIR_NOTIFICACIONES = 7301
        const val PEDIR_PRECISION = 7302
        const val PEDIR_SMS = 7303
        const val PEDIR_FOTO = 7304
        const val PEDIR_LLAMAR = 7305
        val motores: FlutterEngineCache get() = FlutterEngineCache.getInstance()

        /** Dónde está el mapa dentro del APK (va sin comprimir) y dónde guardar la copia, que no entra en la copia de seguridad. */
        fun sitioDelMapa(contexto: Context): Map<String, Any> {
            val carpeta = contexto.noBackupFilesDir
            val datos = mutableMapOf<String, Any>("carpeta" to carpeta.path, "libre" to carpeta.usableSpace)
            try {
                val ficha =
                    contexto.assets.open("flutter_assets/mapa/cuba.json").bufferedReader().use { it.readText() }
                contexto.assets.openFd("flutter_assets/mapa/cuba.pmtiles").use {
                    datos["apk"] = contexto.applicationInfo.sourceDir
                    datos["inicio"] = it.startOffset
                    datos["largo"] = it.length
                }
                datos["ficha"] = ficha
            } catch (_: IOException) {
                // Este APK no trae mapa: se usará la copia, si la hay.
            }
            return datos
        }
    }
}
