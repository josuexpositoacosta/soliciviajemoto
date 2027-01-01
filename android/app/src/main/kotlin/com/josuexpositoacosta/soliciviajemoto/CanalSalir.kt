package com.josuexpositoacosta.soliciviajemoto

import android.Manifest
import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Sale del banco tras pagar por código (lib/features/pago/aviso_pasos_android.dart). Solo marca [SALIR], que no pregunta nada ni mueve
 * dinero: de Dart no llega ningún código. La respuesta no sale de aquí ni se guarda.
 */
class CanalSalir(private val contexto: Context, motor: FlutterEngine) {
    private val telefono = contexto.getSystemService(TelephonyManager::class.java)
    private val datos = contexto.getSharedPreferences("salir_banco", Context.MODE_PRIVATE)

    init {
        MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/salir")
            .setMethodCallHandler { llamada, respuesta ->
                when (llamada.method) {
                    "estado" -> respuesta.success(estado())
                    // Lo que contestó a la explicación. Solo se pregunta una vez.
                    "permiso" -> {
                        datos.edit().putBoolean(PREGUNTADO, true).apply()
                        val pantalla = CanalTurno.pantalla
                        if (llamada.arguments != true || pantalla == null) {
                            respuesta.success(false)
                        } else {
                            pantalla.pedirLlamar { respuesta.success(permitido()) }
                        }
                    }
                    "salir" -> salir { respuesta.success(it) }
                    else -> respuesta.notImplemented()
                }
            }
    }

    /** Lo que impide salir se mira antes de pedir nada. */
    private fun estado(): String = when {
        lineas().isEmpty() -> NO_SE_PUDO
        permitido() -> "listo"
        datos.getBoolean(PREGUNTADO, false) -> SIN_PERMISO
        // Solo se puede preguntar con la app delante; otra vez será.
        CanalTurno.pantalla?.aLaVista != true -> NO_SE_PUDO
        else -> "preguntar"
    }

    private fun permitido() =
        contexto.checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED

    /**
     * Las líneas por las que salir; vacío, a mano. Con dos no se sabe por cuál entró, y se sale por las dos: en la otra no cambia nada.
     * Primero la de las llamadas. Mirarlas no pide permiso; antes de Android 10 sí lo pediría, y con dos se queda a mano.
     */
    private fun lineas(): List<TelephonyManager> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || telefono == null) return emptyList()
        val huecos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            telefono.activeModemCount
        } else {
            @Suppress("DEPRECATION")
            telefono.phoneCount
        }
        val puestas = (0 until huecos).filter { telefono.getSimState(it) == TelephonyManager.SIM_STATE_READY }
        if (puestas.size == 1) return listOf(telefono)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return emptyList()
        val numeros = try {
            puestas.map(::numeroDeLinea)
        } catch (_: RuntimeException) {
            // Algún fabricante podría pedir permiso.
            return emptyList()
        }
        // Saliendo solo por una no se sabría si era la buena.
        if (numeros.any { it == null }) return emptyList()
        val deLlamadas = SubscriptionManager.getDefaultVoiceSubscriptionId()
        return numeros.filterNotNull().sortedByDescending { it == deLlamadas }.map(telefono::createForSubscriptionId)
    }

    @TargetApi(Build.VERSION_CODES.Q)
    private fun numeroDeLinea(ranura: Int): Int? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        SubscriptionManager.getSubscriptionId(ranura)
    } else {
        @Suppress("DEPRECATION")
        contexto.getSystemService(SubscriptionManager::class.java).getSubscriptionIds(ranura)?.firstOrNull()
    }?.takeIf(SubscriptionManager::isValidSubscriptionId)

    /** Una línea detrás de otra: la siguiente, solo cuando contestó la anterior. Si una no contesta a tiempo, ahí acaba. */
    @SuppressLint("MissingPermission")
    private fun salir(contestar: (String) -> Unit) {
        val lineas = lineas()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || lineas.isEmpty()) return contestar(NO_SE_PUDO)
        if (!permitido()) return contestar(SIN_PERMISO)
        val principal = Handler(Looper.getMainLooper())
        // Una por línea; null si falló.
        val respuestas = mutableListOf<String?>()
        var acabado = false
        fun acabar() {
            acabado = true
            principal.removeCallbacksAndMessages(null)
            val salio = respuestas.size == lineas.size && SalidaBanco.salio(respuestas)
            if (salio) {
                Alarmas.mostrar(contexto, RecordatorioPago.CANAL, AVISO, "Saliste de tu banco", "No tienes que hacer nada más.")
            }
            contestar(if (salio) HECHO else NO_SE_PUDO)
        }
        fun marcar() {
            val linea = respuestas.size
            fun recibir(respuesta: String?) {
                if (acabado || respuestas.size != linea) return
                respuestas += respuesta
                if (respuestas.size == lineas.size) acabar() else marcar()
            }
            try {
                lineas[linea].sendUssdRequest(
                    SALIR,
                    object : TelephonyManager.UssdResponseCallback() {
                        override fun onReceiveUssdResponse(t: TelephonyManager, codigo: String, respuesta: CharSequence) =
                            recibir(respuesta.toString())

                        override fun onReceiveUssdResponseFailed(t: TelephonyManager, codigo: String, fallo: Int) =
                            recibir(null)
                    },
                    principal,
                )
            } catch (_: RuntimeException) {
                // Quitaron el permiso entre medias, o este teléfono no lo admite.
                recibir(null)
            }
        }
        principal.postDelayed(::acabar, ESPERA_MS)
        marcar()
    }

    private companion object {
        const val SALIR = "*444*70#"
        const val HECHO = "hecho"
        const val SIN_PERMISO = "sin_permiso"
        const val NO_SE_PUDO = "no_se_pudo"
        const val PREGUNTADO = "preguntado"

        /** 7415 es de [AvisoPasos]. */
        const val AVISO = 7416

        /** Para todas las líneas juntas. */
        const val ESPERA_MS = 45_000L
    }
}
