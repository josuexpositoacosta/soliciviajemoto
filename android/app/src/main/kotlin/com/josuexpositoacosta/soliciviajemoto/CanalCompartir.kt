package com.josuexpositoacosta.soliciviajemoto

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Abre el menú de compartir de Android con un texto. Contesta si se pudo abrir, no si se llegó a mandar. */
class CanalCompartir(contexto: Context, motor: FlutterEngine) {
    init {
        MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/compartir")
            .setMethodCallHandler { llamada, respuesta ->
                if (llamada.method == "texto") {
                    respuesta.success(abrir(contexto, llamada.arguments as String))
                } else {
                    respuesta.notImplemented()
                }
            }
    }

    private fun abrir(contexto: Context, texto: String): Boolean {
        val enviar = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, texto)
        return try {
            // Con el contexto de la app (el motor puede vivir más que la pantalla) hace falta una tarea nueva.
            contexto.startActivity(Intent.createChooser(enviar, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
