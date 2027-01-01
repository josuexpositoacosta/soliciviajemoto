package com.josuexpositoacosta.soliciviajemoto

import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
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
                    "fondo" -> respuesta.success(fondo(contexto))
                    "abrirBateria" -> respuesta.success(abrirBateria(contexto))
                    "abrirInicio" -> respuesta.success(abrirInicio(contexto))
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

    /** Lo que deja a la app seguir cerrada. En Xiaomi un «no» en «sinLimite» no es fiable: MIUI lo guarda aparte. */
    private fun fondo(contexto: Context): Map<String, Any> = mapOf(
        "marca" to Build.MANUFACTURER.lowercase(),
        "sinLimite" to contexto.getSystemService(PowerManager::class.java)
            .isIgnoringBatteryOptimizations(contexto.packageName),
    )

    // Por GitHub y Apklis, no por Play: se puede preguntar directamente.
    @SuppressLint("BatteryLife")
    private fun abrirBateria(contexto: Context): Boolean {
        val pantalla = if (Build.MANUFACTURER.equals("xiaomi", ignoreCase = true)) {
            Intent().setClassName("com.miui.powerkeeper", "com.miui.powerkeeper.ui.HiddenAppsConfigActivity")
                .putExtra("package_name", contexto.packageName)
                .putExtra("package_label", contexto.applicationInfo.loadLabel(contexto.packageManager).toString())
        } else {
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, suyo(contexto))
        }
        return abrir(contexto, pantalla)
    }

    /** La pantalla del fabricante que decide quién sigue en marcha. Ninguna es oficial: pueden faltar en otra versión. */
    private fun abrirInicio(contexto: Context): Boolean = abrir(
        contexto,
        when (Build.MANUFACTURER.lowercase()) {
            "xiaomi" -> Intent().setClassName(
                "com.miui.securitycenter",
                "com.miui.permcenter.autostart.AutoStartManagementActivity",
            )
            // 2 es «Nunca suspender».
            "samsung" -> Intent("com.samsung.android.sm.ACTION_OPEN_CHECKABLE_LISTACTIVITY")
                .setPackage("com.samsung.android.lool")
                .putExtra("activity_type", 2)
            else -> null
        },
    )

    /** La [pantalla] pedida y, si no se puede, los detalles de la app. */
    private fun abrir(contexto: Context, pantalla: Intent?): Boolean {
        val detalles = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, suyo(contexto))
        for (orden in listOfNotNull(pantalla, detalles)) {
            try {
                contexto.startActivity(orden.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (_: ActivityNotFoundException) {
                // Este teléfono no la trae.
            } catch (_: SecurityException) {
                // La trae, pero no la deja abrir.
            }
        }
        return false
    }

    private fun suyo(contexto: Context): Uri = Uri.parse("package:${contexto.packageName}")

    private companion object {
        /** El que dieron por error muchos teléfonos antiguos: no distingue a nadie. */
        const val REPETIDO = "9774d56d682e549c"
    }
}
