package com.josuexpositoacosta.soliciviajemoto

import android.annotation.SuppressLint
import android.content.Context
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
                if (llamada.method == "resumen") respuesta.success(resumen(contexto)) else respuesta.notImplemented()
            }
    }

    @SuppressLint("HardwareIds")
    private fun resumen(contexto: Context): String? {
        val id = Settings.Secure.getString(contexto.contentResolver, Settings.Secure.ANDROID_ID)
        if (id.isNullOrBlank() || id == REPETIDO) return null
        return MessageDigest.getInstance("SHA-256").digest("soliciviajemoto:$id".toByteArray())
            .take(16).joinToString("") { "%02x".format(it) }
    }

    private companion object {
        /** El que dieron por error muchos teléfonos antiguos: no distingue a nadie. */
        const val REPETIDO = "9774d56d682e549c"
    }
}
