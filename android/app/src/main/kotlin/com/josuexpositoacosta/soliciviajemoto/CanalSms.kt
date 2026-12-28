package com.josuexpositoacosta.soliciviajemoto

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Une [EsperaSms] con Dart (lib/features/pago/lector_sms.dart). */
class CanalSms(contexto: Context, motor: FlutterEngine) {
    init {
        val canal = MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/sms")
        val avisar = { canal.invokeMethod("llego", null) }
        EsperaSms.alLlegar = avisar
        motor.addEngineLifecycleListener(
            object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() = Unit

                override fun onEngineWillDestroy() {
                    if (EsperaSms.alLlegar === avisar) EsperaSms.alLlegar = null
                }
            },
        )
        canal.setMethodCallHandler { llamada, respuesta ->
            when (llamada.method) {
                "esperar" -> EsperaSms.esperar(contexto, llamada.arguments as String) { respuesta.success(it) }
                "estado" -> respuesta.success(EsperaSms.estado(contexto))
                "preguntar" -> EsperaSms.preguntar(contexto) { respuesta.success(it) }
                "dejar" -> {
                    EsperaSms.olvidar(contexto)
                    respuesta.success(null)
                }
                else -> respuesta.notImplemented()
            }
        }
    }
}
