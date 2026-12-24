package com.josuexpositoacosta.soliciviajemoto

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Abre Transfermóvil y deja puestos los avisos de pago (lib/features/pago/telefono_pago.dart). */
class CanalPago(contexto: Context, motor: FlutterEngine) {
    init {
        MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/pago")
            .setMethodCallHandler { llamada, respuesta ->
                when (llamada.method) {
                    "hayTransfermovil" -> respuesta.success(transfermovil(contexto) != null)
                    "abrirTransfermovil" -> respuesta.success(abrir(contexto))
                    "recordar" -> {
                        @Suppress("UNCHECKED_CAST")
                        RecordatorioPago.programar(contexto, llamada.arguments as List<Map<String, Any>>)
                        respuesta.success(true)
                    }
                    else -> respuesta.notImplemented()
                }
            }
    }

    private fun transfermovil(contexto: Context): Intent? =
        contexto.packageManager.getLaunchIntentForPackage(TRANSFERMOVIL)

    private fun abrir(contexto: Context): Boolean {
        val abrir = transfermovil(contexto) ?: return false
        return try {
            contexto.startActivity(abrir.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    private companion object {
        const val TRANSFERMOVIL = "cu.etecsa.cubacel.tr.tm"
    }
}
