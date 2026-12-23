package com.josuexpositoacosta.soliciviajemoto

import android.annotation.SuppressLint
import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

/**
 * Reconoce este teléfono aunque se reinstale la app: una licencia es un teléfono. Sale del identificador que Android da a
 * esta app (con otra app u otra firma es distinto, y cambia al restaurar el teléfono de fábrica). A Dart solo llega su resumen:
 * el identificador no sale de aquí. Sin él, null.
 */
class CanalTelefono(contexto: Context, motor: FlutterEngine) {
    init {
        MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/telefono")
            .setMethodCallHandler { llamada, respuesta ->
                when (llamada.method) {
                    "resumen" -> respuesta.success(resumen(contexto))
                    "arranque" -> respuesta.success(arranque(contexto))
                    else -> respuesta.notImplemented()
                }
            }
    }

    @SuppressLint("HardwareIds")
    private fun resumen(contexto: Context): String? {
        val id = Settings.Secure.getString(contexto.contentResolver, Settings.Secure.ANDROID_ID)
        if (id.isNullOrBlank() || id == REPETIDO) return null
        return MessageDigest.getInstance("SHA-256").digest("soliciviajemoto:$id".toByteArray())
            .take(16).joinToString("") { "%02x".format(it) }
    }

    /**
     * Cuántas veces se ha encendido el teléfono y cuánto lleva encendido (contando lo dormido): mide el tiempo pasado aunque
     * le cambien la hora. Si Android no dice cuántas veces, null.
     */
    private fun arranque(contexto: Context): Map<String, Long>? {
        val numero = Settings.Global.getInt(contexto.contentResolver, Settings.Global.BOOT_COUNT, -1)
        if (numero < 0) return null
        return mapOf("numero" to numero.toLong(), "ms" to SystemClock.elapsedRealtime())
    }

    private companion object {
        /** El que dieron por error muchos teléfonos antiguos: no distingue a nadie. */
        const val REPETIDO = "9774d56d682e549c"
    }
}
