package com.josuexpositoacosta.soliciviajemoto

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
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
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !unaLinea() -> NO_SE_PUDO
        permitido() -> "listo"
        datos.getBoolean(PREGUNTADO, false) -> SIN_PERMISO
        // Solo se puede preguntar con la app delante; otra vez será.
        CanalTurno.pantalla?.aLaVista != true -> NO_SE_PUDO
        else -> "preguntar"
    }

    private fun permitido() =
        contexto.checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED

    /** Con dos no se sabe por cuál entró (la eligió en el marcador), y no se adivina. Mirarlo no pide permiso. */
    private fun unaLinea(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || telefono == null) return false
        val huecos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            telefono.activeModemCount
        } else {
            @Suppress("DEPRECATION")
            telefono.phoneCount
        }
        val puestas = (0 until huecos).map { telefono.getSimState(it) }
            .filter { it != TelephonyManager.SIM_STATE_ABSENT }
        return puestas == listOf(TelephonyManager.SIM_STATE_READY)
    }

    @SuppressLint("MissingPermission")
    private fun salir(contestar: (String) -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !unaLinea()) return contestar(NO_SE_PUDO)
        if (!permitido()) return contestar(SIN_PERMISO)
        val principal = Handler(Looper.getMainLooper())
        var contestado = false
        fun acabar(salio: Boolean) {
            if (contestado) return
            contestado = true
            principal.removeCallbacksAndMessages(null)
            if (salio) {
                Alarmas.mostrar(contexto, RecordatorioPago.CANAL, AVISO, "Saliste de tu banco", "No tienes que hacer nada más.")
            }
            contestar(if (salio) HECHO else NO_SE_PUDO)
        }
        principal.postDelayed({ acabar(false) }, ESPERA_MS)
        try {
            telefono.sendUssdRequest(
                SALIR,
                object : TelephonyManager.UssdResponseCallback() {
                    override fun onReceiveUssdResponse(t: TelephonyManager, codigo: String, respuesta: CharSequence) =
                        acabar(SalidaBanco.salio(respuesta.toString()))

                    override fun onReceiveUssdResponseFailed(t: TelephonyManager, codigo: String, fallo: Int) =
                        acabar(false)
                },
                principal,
            )
        } catch (_: RuntimeException) {
            // Quitaron el permiso entre medias, o este teléfono no lo admite.
            acabar(false)
        }
    }

    private companion object {
        const val SALIR = "*444*70#"
        const val HECHO = "hecho"
        const val SIN_PERMISO = "sin_permiso"
        const val NO_SE_PUDO = "no_se_pudo"
        const val PREGUNTADO = "preguntado"

        /** 7415 es de [AvisoPasos]. */
        const val AVISO = 7416
        const val ESPERA_MS = 30_000L
    }
}
